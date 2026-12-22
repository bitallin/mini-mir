#!/usr/bin/env python3
"""Run the Phase 8 realm directory, operations, live content and release checks
against real Go servers, PostgreSQL 16 and Godot.

Scenarios:
* realms   two realm servers share one PostgreSQL database; catalog directory,
           capacity metadata, heartbeat offline derivation, maintenance
           persistence across restart, realm-scoped characters and tickets,
           cross-realm websocket ticket rejection, and public announcements.
* ops      opsadmin provisioning, role/grant permission matrix, input
           validation, announcement/event state changes, active announcement
           limits, audit/directory queries, exact idempotent replays, a
           response-loss retry through a local TCP proxy that drops the server
           reply, and a blocked-table timeout that rolls back cleanly.
* live     one Godot client runs through the normal RealmEntry and HUD flow
           over two realms: realm selector and notice, cross-realm character
           list, welcome bulletin with active event chip and banner, boosted
           auto-hunt kill XP, live urgent announcement push, event stop banner
           and base XP, then server SIGKILL/restart reconnect baseline from
           PostgreSQL. Writes receipts, metrics and nine screenshots.
* release  a legacy schema v7 database with seeded account/character/audit
           rows is backed up, upgraded by the v8 server, serves legacy login
           and new ops actions, backed up again, restored into a new database
           and served again; migration idempotence and newer-schema refusal
           are verified.
* capacity two realm servers each host two map instances with 16 auto-hunt
           account sessions concurrently over one shared database; metrics,
           realm isolation, directory presence and clean shutdown are checked.

Every scenario uses a fresh database on one disposable PostgreSQL 16
container. Exit status is non-zero on any failed check or missing evidence.
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import http.client
import json
import os
import platform
import re
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
MIGRATIONS_DIR = REPO_ROOT / "apps" / "server" / "migrations"
MIGRATION_FILES = [
    "001_characters.sql", "002_combat.sql", "003_growth.sql",
    "004_accounts.sql", "005_quests.sql", "006_pickup_claims_slot.sql",
    "007_maps_audit.sql",
]
MAP_ASHROAD = "map.nightfall_ashroad"
MAP_SANCTUM = "map.crown_sanctum"
HOST = "127.0.0.1"
PORT_RE = re.compile(r"listening on 127\.0\.0\.1:(\d+)")
ERROR_RE = re.compile(r"SCRIPT ERROR|^ERROR:|^Parse Error:", re.MULTILINE)
REQUIRED_SHOTS = [
    "01_realm_select", "02_realm_switch_notice", "03_cross_realm_characters",
    "04_world_event_banner", "05_event_hunt_bonus", "06_urgent_announcement",
    "07_event_ended", "08_after_stop_hunt", "09_reconnected_baseline",
]


class ScenarioError(RuntimeError):
    pass


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ScenarioError(message)


def docker(*args: str, input_data=None, timeout: float = 120.0) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["docker", *args], input=input_data, text=input_data is None or isinstance(input_data, str),
        capture_output=True, timeout=timeout, check=False,
    )


def docker_ok(*args: str, input_data=None, timeout: float = 120.0) -> subprocess.CompletedProcess:
    result = docker(*args, input_data=input_data, timeout=timeout)
    if result.returncode != 0:
        stderr = result.stderr if isinstance(result.stderr, str) else result.stderr.decode("utf-8", "replace")
        raise ScenarioError(f"docker {' '.join(args[:3])} failed ({result.returncode}): {stderr[-2500:]}")
    return result


def reachable(host: str, port: int) -> bool:
    try:
        with socket.create_connection((host, port), timeout=0.3):
            return True
    except OSError:
        return False


def free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind((HOST, 0))
        return int(sock.getsockname()[1])


def write_json(path: Path, payload) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    os.replace(temporary, path)


def wait_until(condition, detail: str, timeout: float = 12.0, interval: float = 0.05):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        value = condition()
        if value:
            return value
        time.sleep(interval)
    raise ScenarioError(detail)


def psql(container: str, database: str, sql: str) -> str:
    result = docker_ok(
        "exec", container, "psql", "-XAt", "-U", "postgres", "-d", database,
        "-v", "ON_ERROR_STOP=1", "-c", sql,
    )
    return result.stdout.strip()


def psql_file(container: str, database: str, path: Path) -> None:
    docker_ok(
        "exec", "-i", container, "psql", "-X", "-U", "postgres", "-d", database,
        "-v", "ON_ERROR_STOP=1", input_data=path.read_bytes(),
    )


def psql_sql_input(container: str, database: str, sql: str) -> None:
    docker_ok(
        "exec", "-i", container, "psql", "-X", "-U", "postgres", "-d", database,
        "-v", "ON_ERROR_STOP=1", input_data=sql,
    )


def pg_dump(container: str, database: str, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("wb") as handle:
        completed = subprocess.run(
            ["docker", "exec", container, "pg_dump", "-U", "postgres", "-d", database],
            stdout=handle, stderr=subprocess.PIPE, timeout=120, check=False,
        )
    if completed.returncode != 0:
        raise ScenarioError(f"pg_dump {database} failed: {completed.stderr.decode('utf-8', 'replace')[-2000:]}")


def pg_restore_file(container: str, database: str, path: Path) -> None:
    completed = subprocess.run(
        ["docker", "exec", "-i", container, "psql", "-X", "-U", "postgres", "-d", database,
         "-v", "ON_ERROR_STOP=1"],
        stdin=path.open("rb"), stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
        timeout=120, check=False,
    )
    if completed.returncode != 0:
        raise ScenarioError(f"restore {database} failed: {completed.stderr.decode('utf-8', 'replace')[-2000:]}")


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(65536), b""):
            digest.update(chunk)
    return digest.hexdigest()


def http_call(url: str, method: str = "GET", token: str = "", body=None, timeout: float = 5.0):
    data = None
    headers = {}
    if body is not None:
        data = json.dumps(body, ensure_ascii=False).encode("utf-8")
        headers["Content-Type"] = "application/json"
    if token:
        headers["Authorization"] = "Bearer " + token
    request = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            raw = response.read()
            status = response.status
    except urllib.error.HTTPError as error:
        raw = error.read()
        status = error.code
    parsed = json.loads(raw.decode("utf-8")) if raw else None
    return status, parsed, raw


def error_code(payload) -> str:
    if isinstance(payload, dict) and isinstance(payload.get("error"), dict):
        return str(payload["error"].get("code", ""))
    return ""


def wait_health(port: int, timeout: float = 10.0) -> None:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            status, _, _ = http_call(f"http://{HOST}:{port}/healthz", timeout=0.5)
            if status == 200:
                return
        except OSError:
            pass
        time.sleep(0.05)
    raise ScenarioError(f"server on port {port} did not become healthy")


class ServerProcess:
    """A compiled realm server process with fixed port and log capture."""

    def __init__(self, args, label: str, output: Path, database_url: str,
                 realm_id: str, realm_name: str, instances: int = 1,
                 map_id: str = MAP_ASHROAD, maps: str = f"{MAP_ASHROAD},{MAP_SANCTUM}",
                 port: int = 0):
        self.args = args
        self.label = label
        self.output = output
        self.database_url = database_url
        self.realm_id = realm_id
        self.realm_name = realm_name
        self.instances = instances
        self.map_id = map_id
        self.maps = maps
        self.port = port or free_port()
        self.proc: subprocess.Popen | None = None
        self.log_paths: list[Path] = []
        self.log_handle = None
        self.start_count = 0

    def start(self) -> int:
        self.start_count += 1
        log_path = self.output / (
            f"{self.label}.log" if self.start_count == 1 else f"{self.label}-{self.start_count}.log"
        )
        self.log_paths.append(log_path)
        self.log_handle = log_path.open("w", encoding="utf-8")
        env = os.environ.copy()
        env["DATABASE_URL"] = self.database_url
        argv = [
            str(Path(self.args.server).resolve()),
            "-addr", f"{HOST}:{self.port}",
            "-content", str(Path(self.args.content).resolve()),
            "-map", self.map_id,
            "-maps", self.maps,
            "-instances", str(self.instances),
            "-realm-id", self.realm_id,
            "-realm-name", self.realm_name,
        ]
        self.proc = subprocess.Popen(
            argv, stdout=self.log_handle, stderr=subprocess.STDOUT,
            env=env, cwd=str(REPO_ROOT),
        )
        deadline = time.monotonic() + 12
        while time.monotonic() < deadline:
            if self.proc.poll() is not None:
                log = self.log_text()
                raise ScenarioError(f"{self.label}: server exited early ({self.proc.returncode})\n{log[-2500:]}")
            if reachable(HOST, self.port):
                try:
                    wait_health(self.port, 2.0)
                    return self.port
                except ScenarioError:
                    pass
            time.sleep(0.05)
        raise ScenarioError(f"{self.label}: server did not listen on {self.port}\n{self.log_text()[-2500:]}")

    def stop(self, sig=signal.SIGTERM, timeout: float = 8.0) -> int:
        if self.proc is None:
            return 0
        if self.proc.poll() is None:
            self.proc.send_signal(sig)
            try:
                self.proc.wait(timeout=timeout)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait(timeout=5)
        code = int(self.proc.returncode)
        if self.log_handle is not None:
            self.log_handle.close()
            self.log_handle = None
        self.proc = None
        return code

    def kill(self) -> int:
        return self.stop(signal.SIGKILL)

    def log_text(self) -> str:
        return "".join(path.read_text(encoding="utf-8", errors="replace") for path in self.log_paths if path.exists())

    @property
    def base(self) -> str:
        return f"http://{HOST}:{self.port}"


def run_opsadmin(args, database_url: str, username: str, role: str, realms: list[str] | None = None,
                 password: str = "nightfall-ops") -> subprocess.CompletedProcess:
    env = os.environ.copy()
    env["MINI_LEGEND_OPS_PASSWORD"] = password
    env.pop("DATABASE_URL", None)
    argv = [
        str(Path(args.opsadmin).resolve()), "-database-url", database_url,
        "-username", username, "-role", role,
    ]
    if realms:
        argv += ["-realms", ",".join(realms)]
    return subprocess.run(argv, capture_output=True, text=True, timeout=30, env=env)


def opsadmin_create(args, database_url: str, username: str, role: str, realms: list[str] | None = None,
                    password: str = "nightfall-ops") -> dict:
    result = run_opsadmin(args, database_url, username, role, realms, password)
    require(result.returncode == 0, f"opsadmin failed for {username}: {result.stderr.strip()}")
    parsed = json.loads(result.stdout)
    operator = parsed.get("operator", {})
    require(operator.get("username") == username and operator.get("role") == role,
            f"opsadmin output mismatch: {parsed}")
    require(password not in result.stdout, "opsadmin echoed plaintext password")
    return operator


def ops_login(base: str, username: str, password: str = "nightfall-ops") -> str:
    status, payload, raw = http_call(
        base + "/api/v1/ops/auth/login", "POST", body={"username": username, "password": password},
    )
    require(status == 200, f"ops login {username} failed: {status} {raw[:400]!r}")
    token = (payload or {}).get("session", {}).get("token", "")
    require(re.fullmatch(r"[0-9a-f]{64}", token) is not None, "ops login token malformed")
    return token


def ops_call(base: str, method: str, path: str, token: str, body=None, timeout: float = 5.0):
    return http_call(base + path, method, token=token, body=body, timeout=timeout)


def create_scenario_db(container: str, prefix: str) -> str:
    name = f"p8_{prefix}_{time.time_ns() % 1000000:06d}"
    psql(container, "postgres", f'DROP DATABASE IF EXISTS "{name}"')
    psql(container, "postgres", f'CREATE DATABASE "{name}"')
    return name


def scenario_db_url(host: str, port: int, name: str) -> str:
    return f"postgres://postgres:phase1_test_only@{host}:{port}/{name}?sslmode=disable"


def wait_catalog(base: str, expected: dict[str, str], timeout: float = 10.0) -> list[dict]:
    """Wait until every realm appears and is open; returns the catalog list."""
    last = None

    def check():
        nonlocal last
        try:
            status, payload, _ = http_call(base + "/api/v1/realms", timeout=1.0)
            if status != 200 or not isinstance(payload, dict):
                return None
            entries = payload.get("realms", [])
            last = entries
            by_id = {entry.get("id"): entry for entry in entries if isinstance(entry, dict)}
            for realm_id, api_base in expected.items():
                entry = by_id.get(realm_id)
                if not entry or entry.get("status") != "open" or entry.get("api_base") != api_base:
                    return None
            return entries
        except OSError:
            return None

    try:
        return wait_until(check, f"realm catalog did not reach expected open state: {last}", timeout)
    except ScenarioError:
        raise ScenarioError(f"realm catalog did not reach expected open state (wanted {expected}, last {last})")


def ws_handshake_hello(port: int, content_version: str, payload: dict, timeout: float = 5.0) -> dict:
    """Minimal RFC6455 client that sends one text frame and reads one JSON reply."""
    sock = socket.create_connection((HOST, port), timeout=timeout)
    try:
        key = base64.b64encode(os.urandom(16)).decode("ascii")
        request = (
            f"GET /world?slot=0 HTTP/1.1\r\nHost: {HOST}:{port}\r\n"
            "Upgrade: websocket\r\nConnection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n"
        )
        sock.sendall(request.encode("ascii"))
        header = b""
        while b"\r\n\r\n" not in header:
            chunk = sock.recv(4096)
            if not chunk:
                raise ScenarioError("websocket handshake closed early")
            header += chunk
        head, _, rest = header.partition(b"\r\n\r\n")
        status_line = head.split(b"\r\n", 1)[0]
        require(b" 101 " in status_line, f"websocket handshake rejected: {status_line!r}")
        data = json.dumps(payload).encode("utf-8")
        mask = os.urandom(4)
        length = len(data)
        if length < 126:
            frame = bytes([0x81, 0x80 | length]) + mask
        elif length < 65536:
            frame = bytes([0x81, 0x80 | 126]) + length.to_bytes(2, "big") + mask
        else:
            frame = bytes([0x81, 0x80 | 127]) + length.to_bytes(8, "big") + mask
        masked = bytes(byte ^ mask[index % 4] for index, byte in enumerate(data))
        sock.sendall(frame + masked)

        buffer = bytearray(rest)

        def read_exact(count: int) -> bytes:
            while len(buffer) < count:
                chunk = sock.recv(65536)
                if not chunk:
                    raise ScenarioError("websocket closed before reply")
                buffer.extend(chunk)
            result = bytes(buffer[:count])
            del buffer[:count]
            return result

        while True:
            first = read_exact(2)
            opcode = first[0] & 0x0F
            masked_reply = bool(first[1] & 0x80)
            length = first[1] & 0x7F
            if length == 126:
                length = int.from_bytes(read_exact(2), "big")
            elif length == 127:
                length = int.from_bytes(read_exact(8), "big")
            mask_key = read_exact(4) if masked_reply else b""
            body = read_exact(length)
            if masked_reply:
                body = bytes(byte ^ mask_key[index % 4] for index, byte in enumerate(body))
            if opcode == 0x1:
                return json.loads(body.decode("utf-8"))
            if opcode == 0x8:
                raise ScenarioError("websocket closed with no JSON reply")
    finally:
        sock.close()


def png_info(path: Path) -> tuple[int, int, int]:
    raw = path.read_bytes()
    require(raw[:8] == b"\x89PNG\r\n\x1a\n", f"{path.name} is not a PNG")
    width = int.from_bytes(raw[16:20], "big")
    height = int.from_bytes(raw[20:24], "big")
    return width, height, len(raw)


def load_content_version(args) -> str:
    bundle = json.loads(Path(args.content).read_text(encoding="utf-8"))
    version = str(bundle.get("content_version", ""))
    require(re.fullmatch(r"[0-9a-f]{64}", version) is not None, "compiled content version malformed")
    require("event.ash_tide" in bundle.get("events", {}), "compiled content lacks event.ash_tide")
    return version


def scenario_realms(args, output: Path, container: str, host: str, port: int) -> dict:
    scenario_dir = output / "realms"
    if scenario_dir.exists():
        shutil.rmtree(scenario_dir)
    scenario_dir.mkdir(parents=True)
    database = create_scenario_db(container, "realms")
    database_url = scenario_db_url(host, port, database)
    suffix = f"{time.time_ns() % 1000000:06d}"
    realm_a = f"realm.p8.realms_a_{suffix[:4]}"
    realm_b = f"realm.p8.realms_b_{suffix[:4]}"
    version = load_content_version(args)
    server_a = ServerProcess(args, "server-a", scenario_dir, database_url, realm_a, "晨曦之门", instances=2)
    server_b = ServerProcess(args, "server-b", scenario_dir, database_url, realm_b, "暮色港湾", instances=2)
    evidence: dict = {"database": database, "realms": [realm_a, realm_b]}
    host_a = host_b = 0
    try:
        host_a = server_a.start()
        host_b = server_b.start()
        base_a, base_b = server_a.base, server_b.base
        expected = {realm_a: base_a, realm_b: base_b}
        entries = wait_catalog(base_a, expected)
        require([entry.get("id") for entry in entries] == sorted(expected),
                f"catalog realm IDs/order mismatch: {entries}")
        by_id = {entry["id"]: entry for entry in entries}
        for realm_id, base, display in (
            (realm_a, base_a, "晨曦之门"), (realm_b, base_b, "暮色港湾"),
        ):
            entry = by_id[realm_id]
            require(entry["display_name"] == display, f"display_name mismatch: {entry}")
            require(entry["status"] == "open" and entry["api_base"] == base, f"catalog live entry mismatch: {entry}")
            require(entry["map_id"] == MAP_ASHROAD and entry["content_version"] == version,
                    f"catalog map/content mismatch: {entry}")
            require(int(entry["players_online"]) == 0, f"unexpected initial players_online: {entry}")
            require(int(entry["max_players_per_map"]) == 24 and int(entry["map_instances"]) == 2,
                    f"catalog capacity fields mismatch: {entry}")
            require(int(entry["capacity_sessions"]) == 48 and int(entry["max_characters_per_account"]) == 4,
                    f"catalog capacity totals mismatch: {entry}")
        evidence["initial_catalog"] = entries
        evidence["content_version"] = version

        # Shared global account; characters are realm-scoped and limits independent.
        username = "realm_" + suffix
        password = "nightfall-realm"
        status, payload, raw = http_call(base_a + "/api/v1/accounts", "POST",
                                         body={"username": username, "password": password})
        require(status == 201, f"account register failed: {status} {raw[:400]!r}")
        token = payload["session"]["token"]
        char_name_a = "晨誓" + suffix[:4]
        status, payload, raw = http_call(base_a + "/api/v1/characters", "POST", token=token,
                                         body={"name": char_name_a})
        require(status == 201, f"realm A character create failed: {status} {raw[:400]!r}")
        char_a = payload["character"]["id"]
        status, payload, _ = http_call(base_a + "/api/v1/characters", "GET", token=token)
        require(status == 200 and payload["realm_id"] == realm_a and len(payload["characters"]) == 1
                and payload["characters"][0]["id"] == char_a, "realm A character list mismatch")
        status, payload, _ = http_call(base_b + "/api/v1/characters", "GET", token=token)
        require(status == 200 and payload["realm_id"] == realm_b and payload["characters"] == [],
                f"realm B leaked realm A characters: {payload}")
        status, payload, raw = http_call(base_b + "/api/v1/characters", "POST", token=token,
                                         body={"name": char_name_a})
        require(status == 201, f"same character name on realm B failed: {status} {raw[:400]!r}")
        char_b = payload["character"]["id"]
        for index, prefix in enumerate(("甲", "乙", "丙")):
            status, _, raw = http_call(base_a + "/api/v1/characters", "POST", token=token,
                                       body={"name": f"{prefix}{suffix[:5]}"})
            require(status == 201, f"realm A character slot {index + 2} failed: {status} {raw[:300]!r}")
        status, payload, _ = http_call(base_a + "/api/v1/characters", "POST", token=token,
                                       body={"name": f"丁{suffix[:5]}"})
        require(status == 409 and error_code(payload) == "character_limit",
                f"realm A character limit not enforced: {status} {payload}")
        status, payload, raw = http_call(base_b + "/api/v1/characters", "POST", token=token,
                                         body={"name": f"湾{suffix[:5]}"})
        require(status == 201, f"realm B slots blocked by realm A limit: {status} {raw[:300]!r}")

        status, payload, _ = http_call(base_b + f"/api/v1/characters/{char_a}/enter", "POST", token=token)
        require(status == 404 and error_code(payload) == "character_not_found",
                f"cross-realm enter was not rejected: {status} {payload}")
        status, payload, raw = http_call(base_a + f"/api/v1/characters/{char_a}/enter", "POST", token=token)
        require(status == 200 and payload["realm_id"] == realm_a and payload["map_id"] == MAP_ASHROAD,
                f"realm A enter failed: {status} {raw[:400]!r}")
        ticket = payload["ticket"]
        require(re.fullmatch(r"[0-9a-f]{64}", ticket) is not None, "ticket malformed")
        evidence["account"] = {
            "username": username, "character_a": char_a, "character_b": char_b,
            "character_limit": "character_limit", "cross_realm_enter": "character_not_found",
            "ticket_ws_path": payload.get("ws_path"),
        }

        # A ticket issued by realm A must be rejected by realm B's world socket.
        ws_request = {"type": "hello", "protocol": 2, "content_version": version, "ticket": ticket}
        rejected = ws_handshake_hello(host_b, version, ws_request)
        require(rejected == {"type": "rejected", "code": "ticket_invalid"},
                f"cross-realm websocket ticket was not rejected: {rejected}")
        random_ticket = os.urandom(32).hex()
        forged = ws_handshake_hello(host_b, version, dict(ws_request, ticket=random_ticket))
        require(forged == {"type": "rejected", "code": "ticket_invalid"},
                f"forged ticket was not rejected: {forged}")
        evidence["ticket_rejection"] = {"cross_realm": rejected, "forged": forged}

        # Realm status from the database gates account entry immediately.
        psql(container, database, f"UPDATE realms SET status='maintenance' WHERE realm_id='{realm_a}'")
        status, payload, _ = http_call(base_a + f"/api/v1/characters/{char_a}/enter", "POST", token=token)
        require(status == 503 and error_code(payload) == "realm_closed",
                f"maintenance enter was not rejected: {status} {payload}")
        psql(container, database, f"UPDATE realms SET status='open' WHERE realm_id='{realm_a}'")
        status, payload, raw = http_call(base_a + f"/api/v1/characters/{char_a}/enter", "POST", token=token)
        require(status == 200, f"enter after maintenance failed: {status} {raw[:300]!r}")
        evidence["maintenance_enter"] = {"closed_status": 503, "realm_closed_code": "realm_closed", "restored_status": status}

        # Ops-admin provisioning and realm-scoped public announcements.
        op_a = opsadmin_create(args, database_url, "p8ra_" + suffix, "operator", [realm_a])
        op_b = opsadmin_create(args, database_url, "p8rb_" + suffix, "operator", [realm_b])
        token_a = ops_login(base_a, op_a["username"])
        token_b = ops_login(base_b, op_b["username"])
        status, payload, raw = ops_call(base_a, "POST", f"/api/v1/ops/realms/{realm_a}/announcements", token_a, {
            "request_id": "realm-ann-a-" + suffix, "text": "晨曦之门公告", "kind": "normal", "duration_s": 600,
        })
        require(status == 201, f"realm A announcement publish failed: {status} {raw[:300]!r}")
        status, payload, raw = ops_call(base_b, "POST", f"/api/v1/ops/realms/{realm_b}/announcements", token_b, {
            "request_id": "realm-ann-b-" + suffix, "text": "暮色港湾紧急公告", "kind": "urgent", "duration_s": 600,
        })
        require(status == 201, f"realm B announcement publish failed: {status} {raw[:300]!r}")
        listing_checks = {}
        for label, base, target, expected_text, expected_kind, expected_len in (
            ("a_reads_a", base_a, realm_a, "晨曦之门公告", "normal", 1),
            ("a_reads_b", base_a, realm_b, "暮色港湾紧急公告", "urgent", 1),
            ("b_reads_a", base_b, realm_a, "晨曦之门公告", "normal", 1),
        ):
            status, payload, raw = http_call(f"{base}/api/v1/realms/{target}/announcements")
            items = (payload or {}).get("announcements", [])
            require(status == 200 and payload.get("realm_id") == target and len(items) == expected_len
                    and items[0]["text"] == expected_text and items[0]["kind"] == expected_kind,
                    f"public announcement query {label} mismatch: {status} {raw[:300]!r}")
            listing_checks[label] = items
        status, payload, _ = http_call(f"{base_a}/api/v1/realms/realm.missing/announcements")
        require(status == 404 and error_code(payload) == "realm_not_found",
                f"unknown realm announcements did not 404: {status} {payload}")
        psql(container, database,
             f"UPDATE announcements SET expires_at = now() - interval '1 second' WHERE realm_id='{realm_b}'")
        status, payload, _ = http_call(f"{base_a}/api/v1/realms/{realm_b}/announcements")
        require(status == 200 and payload["announcements"] == [], "expired announcement was still public")
        evidence["announcements"] = listing_checks

        # Heartbeat liveness: a killed realm turns offline after the timeout.
        code = server_b.kill()
        evidence["realm_b_killed"] = code
        offline_started = time.monotonic()
        offline_entry = wait_until(
            lambda: next((entry for entry in http_call(base_a + "/api/v1/realms")[1]["realms"]
                          if entry["id"] == realm_b and entry["status"] == "offline"), None),
            "killed realm did not turn offline after heartbeat timeout", timeout=6.0,
        )
        evidence["offline_detection_s"] = round(time.monotonic() - offline_started, 2)

        # Explicit maintenance survives a restart; heartbeat does not reset it.
        psql(container, database, f"UPDATE realms SET status='maintenance' WHERE realm_id='{realm_b}'")
        host_b = server_b.start()
        require(server_b.port == host_b, "realm B restart changed port")
        time.sleep(0.9)
        status, payload, _ = http_call(base_a + "/api/v1/realms")
        entry_b = next(entry for entry in payload["realms"] if entry["id"] == realm_b)
        require(entry_b["status"] == "maintenance", f"maintenance did not persist across restart: {entry_b}")
        require(psql(container, database, f"SELECT status FROM realms WHERE realm_id='{realm_b}'") == "maintenance",
                "maintenance status was reset by server restart")
        evidence["restart_maintenance"] = entry_b
        psql(container, database, f"UPDATE realms SET status='open' WHERE realm_id='{realm_b}'")
        open_entry = wait_until(
            lambda: next((entry for entry in http_call(base_a + "/api/v1/realms")[1]["realms"]
                          if entry["id"] == realm_b and entry["status"] == "open"), None),
            "realm B did not return to open", timeout=3.0,
        )
        evidence["heartbeat_restored"] = open_entry
        evidence["offline_entry"] = offline_entry
        evidence["db_realm_rows"] = psql(container, database, "SELECT count(*) FROM realms")
        require(evidence["db_realm_rows"] == "2", "unexpected realm row count")

        exit_a = server_a.stop()
        exit_b = server_b.stop()
        require(exit_a == 0 and exit_b == 0, f"servers did not stop cleanly: a={exit_a} b={exit_b}")
        for label, server in (("a", server_a), ("b", server_b)):
            require("panic:" not in server.log_text(), f"server {label} log contains panic")
        evidence["exit_codes"] = {"a": exit_a, "b": exit_b}
        evidence["result"] = "pass"
        write_json(scenario_dir / "summary.json", evidence)
        return evidence
    finally:
        for server in (server_a, server_b):
            if server.proc is not None:
                try:
                    server.kill()
                except Exception:
                    pass


class LossyProxy:
    """One-request HTTP forwarding proxy that can drop a completed response."""

    def __init__(self, target_host: str, target_port: int):
        self.target_host = target_host
        self.target_port = target_port
        self.listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.listener.bind((HOST, 0))
        self.listener.listen(8)
        self.listener.settimeout(0.2)
        self.port = int(self.listener.getsockname()[1])
        self._stop = threading.Event()
        self._lock = threading.Lock()
        self._drop_next = False
        self.backend_responses: list[bytes] = []
        self.dropped = 0
        self.forwarded = 0
        self._thread = threading.Thread(target=self._serve, daemon=True)
        self._thread.start()

    def arm_drop(self) -> None:
        with self._lock:
            self._drop_next = True

    def _serve(self) -> None:
        while not self._stop.is_set():
            try:
                client, _ = self.listener.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            try:
                self._handle(client)
            finally:
                client.close()

    def _handle(self, client: socket.socket) -> None:
        client.settimeout(5.0)
        data = bytearray()
        while b"\r\n\r\n" not in data:
            chunk = client.recv(4096)
            if not chunk:
                return
            data.extend(chunk)
        head, _, rest = bytes(data).partition(b"\r\n\r\n")
        content_length = 0
        for line in head.split(b"\r\n")[1:]:
            if line.lower().startswith(b"content-length:"):
                content_length = int(line.split(b":", 1)[1].strip())
        body = bytearray(rest)
        while len(body) < content_length:
            chunk = client.recv(4096)
            if not chunk:
                break
            body.extend(chunk)
        request = head + b"\r\n\r\n" + bytes(body[:content_length])
        backend = socket.create_connection((self.target_host, self.target_port), timeout=5.0)
        try:
            backend.settimeout(8.0)
            backend.sendall(request)
            response = bytearray()
            while True:
                try:
                    chunk = backend.recv(65536)
                except socket.timeout:
                    break
                if not chunk:
                    break
                response.extend(chunk)
        finally:
            backend.close()
        self.backend_responses.append(bytes(response))
        with self._lock:
            drop = self._drop_next
            self._drop_next = False
            if drop:
                self.dropped += 1
            else:
                self.forwarded += 1
        if not drop and response:
            client.sendall(response)

    def close(self) -> None:
        self._stop.set()
        try:
            self.listener.close()
        except OSError:
            pass
        self._thread.join(timeout=2.0)


def timeout_post(url: str, token: str, body: dict, timeout: float) -> str:
    """POST a JSON body and return the failure class when the client times out."""
    try:
        http_call(url, "POST", token=token, body=body, timeout=timeout)
        return "unexpected-success"
    except Exception as error:  # noqa: BLE001 - timing failure identity is evidence
        return f"{type(error).__name__}:{error}"


def start_table_lock(container: str, database: str, table: str, sleep_s: float = 2.5):
    sql = f"BEGIN; LOCK TABLE {table} IN ACCESS EXCLUSIVE MODE; SELECT pg_sleep({sleep_s}); COMMIT;"
    proc = subprocess.Popen(
        ["docker", "exec", container, "psql", "-X", "-U", "postgres", "-d", database,
         "-v", "ON_ERROR_STOP=1", "-c", sql],
        stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
    )
    wait_until(
        lambda: psql(container, database,
                     f"SELECT count(*) FROM pg_locks WHERE relation='{table}'::regclass "
                     "AND mode='AccessExclusiveLock' AND granted") == "1",
        f"table lock on {table} did not become active", timeout=4.0,
    )
    return proc


def scenario_ops(args, output: Path, container: str, host: str, port: int) -> dict:
    scenario_dir = output / "ops"
    if scenario_dir.exists():
        shutil.rmtree(scenario_dir)
    scenario_dir.mkdir(parents=True)
    database = create_scenario_db(container, "ops")
    database_url = scenario_db_url(host, port, database)
    suffix = f"{time.time_ns() % 1000000:06d}"
    realm_a = f"realm.p8.ops_a_{suffix[:4]}"
    realm_b = f"realm.p8.ops_b_{suffix[:4]}"
    server_a = ServerProcess(args, "server-a", scenario_dir, database_url, realm_a, "操作甲")
    server_b = ServerProcess(args, "server-b", scenario_dir, database_url, realm_b, "操作乙")
    proxy: LossyProxy | None = None
    evidence: dict = {"database": database, "realms": [realm_a, realm_b]}
    try:
        port_a = server_a.start()
        port_b = server_b.start()
        base_a, base_b = server_a.base, server_b.base
        wait_catalog(base_a, {realm_a: base_a, realm_b: base_b})

        viewer_name = "p8v_" + suffix
        operator_name = "p8op_" + suffix
        admin_name = "p8a_" + suffix
        viewer_b_name = "p8vb_" + suffix
        op_password = "nightfall-ops"

        # opsadmin provisions operators and realms out of band.
        viewer = opsadmin_create(args, database_url, viewer_name, "viewer", [realm_a])
        operator = opsadmin_create(args, database_url, operator_name, "operator", [realm_a])
        admin = opsadmin_create(args, database_url, admin_name, "admin")
        viewer_b = opsadmin_create(args, database_url, viewer_b_name, "viewer", [realm_b])
        duplicate = run_opsadmin(args, database_url, operator_name, "operator", [realm_a])
        require(duplicate.returncode != 0 and "already exists" in duplicate.stderr,
                f"duplicate opsadmin username was accepted: {duplicate.stdout} {duplicate.stderr}")
        missing_grant = run_opsadmin(args, database_url, "p8mg_" + suffix, "operator", [])
        require(missing_grant.returncode != 0 and "require at least one" in missing_grant.stderr,
                f"operator without realm grant accepted: {missing_grant.stderr}")
        missing_realm = run_opsadmin(args, database_url, "p8mr_" + suffix, "operator", ["realm.missing"])
        require(missing_realm.returncode != 0 and "not registered" in missing_realm.stderr,
                f"grant for unregistered realm accepted: {missing_realm.stderr}")
        bad_role = run_opsadmin(args, database_url, "p8br_" + suffix, "owner", [realm_a])
        require(bad_role.returncode != 0 and "role must be" in bad_role.stderr,
                f"invalid opsadmin role accepted: {bad_role.stderr}")
        row = psql(container, database,
                   f"SELECT octet_length(password_hash)||','||octet_length(password_salt)||','||password_iterations "
                   f"FROM ops_accounts WHERE username='{operator_name}'")
        require(row == "32,16,210000", f"stored ops password parameters mismatch: {row}")
        grants = {
            "operator": psql(container, database,
                             f"SELECT count(*) FROM ops_realm_grants WHERE operator_id='{operator['id']}'"),
            "viewer": psql(container, database,
                           f"SELECT count(*) FROM ops_realm_grants WHERE operator_id='{viewer['id']}'"),
            "admin": psql(container, database,
                          f"SELECT count(*) FROM ops_realm_grants WHERE operator_id='{admin['id']}'"),
        }
        require(grants == {"operator": "1", "viewer": "1", "admin": "0"},
                f"opsadmin grant rows mismatch: {grants}")
        evidence["opsadmin"] = {
            "operator": operator, "viewer": viewer, "admin": admin, "viewer_b": viewer_b,
            "grants": grants, "password_row": row, "duplicate_error": duplicate.stderr.strip(),
            "missing_grant_error": missing_grant.stderr.strip(),
            "missing_realm_error": missing_realm.stderr.strip(),
        }

        # Login errors and player-session rejection.
        status, payload, _ = http_call(base_a + "/api/v1/ops/auth/login", "POST",
                                       body={"username": viewer_name, "password": "wrong-password"})
        require(status == 401 and error_code(payload) == "invalid_credentials",
                f"wrong ops password not rejected: {status} {payload}")
        status, payload, _ = http_call(base_a + "/api/v1/ops/auth/login", "POST",
                                       body={"username": "p8missing", "password": op_password})
        require(status == 401 and error_code(payload) == "invalid_credentials",
                f"unknown ops user not rejected: {status} {payload}")
        status, payload, _ = http_call(base_a + "/api/v1/ops/realms")
        require(status == 401 and error_code(payload) == "unauthorized", f"anonymous ops read accepted: {status}")
        token_viewer = ops_login(base_a, viewer_name, op_password)
        token_operator = ops_login(base_a, operator_name, op_password)
        token_admin = ops_login(base_a, admin_name, op_password)
        token_viewer_b = ops_login(base_b, viewer_b_name, op_password)
        player_user = "p8player_" + suffix[:4]
        status, payload, raw = http_call(base_a + "/api/v1/accounts", "POST",
                                         body={"username": player_user, "password": "nightfall-player"})
        require(status == 201, f"player account register failed for ops scenario: {status} {raw[:300]!r}")
        player_token = payload["session"]["token"]
        status, payload, _ = ops_call(base_a, "GET", "/api/v1/ops/realms", player_token)
        require(status == 401 and error_code(payload) == "unauthorized",
                f"player session accepted by ops API: {status} {payload}")
        status, payload, _ = ops_call(base_a, "GET", "/api/v1/ops/realms", "0" * 64)
        require(status == 401, "bogus ops token accepted")

        # Permission matrix: viewer reads granted realm, operator mutates, admin sees all.
        status, payload, _ = ops_call(base_a, "GET", "/api/v1/ops/realms", token_viewer)
        require(status == 200 and [entry["id"] for entry in payload["realms"]] == [realm_a],
                f"viewer directory scope mismatch: {payload}")
        status, payload, _ = ops_call(base_a, "GET", "/api/v1/ops/realms", token_admin)
        require(status == 200 and {entry["id"] for entry in payload["realms"]} == {realm_a, realm_b},
                f"admin directory scope mismatch: {payload}")
        status, payload, _ = ops_call(base_a, "GET", f"/api/v1/ops/realms/{realm_b}/state", token_viewer)
        require(status == 403 and error_code(payload) == "forbidden_realm",
                f"viewer read ungranted realm: {status} {payload}")
        status, payload, _ = ops_call(base_b, "GET", f"/api/v1/ops/realms/{realm_b}/state", token_viewer_b)
        require(status == 200, f"viewer with realm B grant could not read state: {status} {payload}")
        status, payload, _ = ops_call(base_a, "GET", "/api/v1/ops/realms/realm.missing/state", token_admin)
        require(status == 404 and error_code(payload) == "realm_not_found",
                f"missing realm state did not 404: {status} {payload}")
        announcement_url = base_a + f"/api/v1/ops/realms/{realm_a}/announcements"
        status, payload, _ = ops_call(base_a, "POST", f"/api/v1/ops/realms/{realm_a}/announcements",
                                      token_viewer, {"request_id": "view-deny-" + suffix, "text": "只读账号", "kind": "normal", "duration_s": 600})
        require(status == 403 and error_code(payload) == "forbidden",
                f"viewer publish not forbidden: {status} {payload}")
        status, payload, _ = ops_call(base_a, "POST", f"/api/v1/ops/realms/{realm_b}/announcements",
                                      token_operator, {"request_id": "realm-deny-" + suffix, "text": "越权区服", "kind": "normal", "duration_s": 600})
        require(status == 403 and error_code(payload) == "forbidden_realm",
                f"operator published outside grant: {status} {payload}")
        status, payload, _ = ops_call(base_a, "POST", f"/api/v1/ops/realms/{realm_a}/status",
                                      token_operator, {"request_id": "stat-deny-" + suffix, "status": "maintenance"})
        require(status == 403 and error_code(payload) == "forbidden",
                f"operator changed realm status: {status} {payload}")

        # Input validation failures never leave request or audit rows.
        invalid_cases = [
            ({"request_id": "short", "text": "公告", "kind": "normal"}, "invalid_request_id"),
            ({"request_id": "p8bad1-" + suffix, "text": "   ", "kind": "normal"}, "invalid_text"),
            ({"request_id": "p8bad2-" + suffix, "text": "第一行\n第二行", "kind": "normal"}, "invalid_text"),
            ({"request_id": "p8bad3-" + suffix, "text": "潮" * 61, "kind": "normal"}, "invalid_text"),
            ({"request_id": "p8bad4-" + suffix, "text": "公告", "kind": "system"}, "invalid_kind"),
            ({"request_id": "p8bad5-" + suffix, "text": "公告", "kind": "normal", "duration_s": 29}, "invalid_duration"),
            ({"request_id": "p8bad6-" + suffix, "text": "公告", "kind": "normal", "duration_s": 86401}, "invalid_duration"),
        ]
        for body, want_code in invalid_cases:
            status, payload, _ = http_call(announcement_url, "POST", token=token_operator, body=body)
            require(status == 400 and error_code(payload) == want_code,
                    f"invalid publish {body}: expected {want_code}, got {status} {payload}")
        require(psql(container, database, f"SELECT count(*) FROM ops_requests WHERE realm_id='{realm_a}'") == "0",
                "validation failures left idempotency rows")
        require(psql(container, database, f"SELECT count(*) FROM ops_audit WHERE realm_id='{realm_a}'") == "0",
                "validation failures left audit rows")

        def publish(body: dict, base: str = base_a, token: str = token_operator):
            url = f"{base}/api/v1/ops/realms/{realm_a}/announcements"
            return http_call(url, "POST", token=token, body=body)

        first_req = {"request_id": "ann-one-" + suffix, "text": "公告一：古道维护", "kind": "normal", "duration_s": 600}
        status, payload, raw = publish(first_req)
        require(status == 201 and payload.get("replayed") is False, f"first publish failed: {status} {raw[:400]!r}")
        ann1 = payload["announcement"]["id"]
        status, payload, _ = publish(first_req)
        require(status == 200 and payload.get("replayed") is True and payload["announcement"]["id"] == ann1,
                f"first publish replay mismatch: {status} {payload}")
        reused = dict(first_req, text="篡改后的内容")
        status, payload, _ = publish(reused)
        require(status == 409 and error_code(payload) == "request_reused",
                f"request id reuse with different payload not rejected: {status} {payload}")
        require(psql(container, database, f"SELECT count(*) FROM announcements WHERE realm_id='{realm_a}'") == "1",
                "replayed publish duplicated announcement")
        require(psql(container, database, f"SELECT count(*) FROM ops_audit WHERE realm_id='{realm_a}'") == "1",
                "replayed publish duplicated audit")

        status, payload, raw = publish({"request_id": "ann-two-" + suffix, "text": "紧急：灰烬潮汐将至", "kind": "urgent", "duration_s": 600})
        require(status == 201, f"second publish failed: {status} {raw[:300]!r}")
        ann2 = payload["announcement"]["id"]
        status, payload, raw = publish({"request_id": "ann-three-" + suffix, "text": "公告三：活动提示", "kind": "normal", "duration_s": 600})
        require(status == 201, f"third publish failed: {status} {raw[:300]!r}")
        ann3 = payload["announcement"]["id"]
        limit_req = {"request_id": "ann-limit-" + suffix, "text": "公告四：名额已满", "kind": "normal", "duration_s": 600}
        status, payload, _ = publish(limit_req)
        require(status == 409 and error_code(payload) == "announcement_limit",
                f"active announcement limit not enforced: {status} {payload}")
        require(psql(container, database,
                     f"SELECT count(*) FROM ops_requests WHERE realm_id='{realm_a}' AND request_id='ann-limit-{suffix}'") == "0",
                "failed limit request left an idempotency row")
        require(psql(container, database, f"SELECT count(*) FROM ops_audit WHERE realm_id='{realm_a}'") == "3",
                "failed limit request left an audit row")

        revoke2_req = {"request_id": "rev-two-" + suffix}
        revoke2_url = announcement_url + f"/{ann2}/revoke"
        status, payload, raw = http_call(revoke2_url, "POST", token=token_operator, body=revoke2_req)
        require(status == 200 and payload.get("replayed") is False
                and payload["announcement"]["status"] == "revoked", f"revoke failed: {status} {raw[:300]!r}")
        status, payload, _ = http_call(revoke2_url, "POST", token=token_operator, body=revoke2_req)
        require(status == 200 and payload.get("replayed") is True, f"revoke replay mismatch: {status} {payload}")
        status, payload, _ = http_call(revoke2_url, "POST", token=token_operator,
                                       body={"request_id": "rev-two-b-" + suffix})
        require(status == 409 and error_code(payload) == "announcement_revoked",
                f"double revoke not rejected: {status} {payload}")
        status, payload, _ = http_call(announcement_url + "/00000000-0000-0000-0000-000000000000/revoke",
                                       "POST", token=token_operator, body={"request_id": "rev-missing-" + suffix})
        require(status == 404 and error_code(payload) == "announcement_not_found",
                f"missing announcement revoke mismatch: {status} {payload}")
        status, payload, raw = publish(limit_req)
        require(status == 201 and payload.get("replayed") is False, f"retry after revoke failed: {status} {raw[:300]!r}")
        ann4 = payload["announcement"]["id"]
        require(psql(container, database, f"SELECT count(*) FROM ops_audit WHERE realm_id='{realm_a}'") == "5",
                "audit count mismatch after revoke/publish sequence")
        evidence["announcements_before_proxy"] = {"ids": [ann1, ann2, ann3, ann4], "active": 3, "audit": 5}

        # Free one active slot, then drop the server's HTTP response and retry
        # the same request id against the normal endpoint.
        status, payload, raw = http_call(announcement_url + f"/{ann3}/revoke", "POST",
                                         token=token_operator, body={"request_id": "rev-three-" + suffix})
        require(status == 200, f"pre-proxy revoke failed: {status} {raw[:300]!r}")
        proxy = LossyProxy(HOST, port_a)
        proxy.arm_drop()
        lost_req = {"request_id": "lost-resp-" + suffix, "text": "响应丢失后重试", "kind": "normal", "duration_s": 600}
        lost_body = json.dumps(lost_req, ensure_ascii=False).encode("utf-8")
        connection = http.client.HTTPConnection(HOST, proxy.port, timeout=5)
        client_error = ""
        try:
            connection.request("POST", f"/api/v1/ops/realms/{realm_a}/announcements", body=lost_body, headers={
                "Content-Type": "application/json", "Authorization": "Bearer " + token_operator,
                "Connection": "close",
            })
            connection.getresponse()
        except Exception as error:  # noqa: BLE001 - client disconnect is the expected incident
            client_error = f"{type(error).__name__}:{error}"
        finally:
            connection.close()
        require(client_error != "", "lossy proxy did not lose the response")
        require(len(proxy.backend_responses) == 1, "lossy proxy did not capture one backend response")
        backend_raw = proxy.backend_responses[0]
        backend_head, _, backend_body = backend_raw.partition(b"\r\n\r\n")
        require(b" 201 " in backend_head, f"backend did not commit before response loss: {backend_head!r}")
        backend_json = json.loads(backend_body.decode("utf-8"))
        lost_ann = backend_json["announcement"]["id"]
        require(psql(container, database,
                     f"SELECT count(*) FROM announcements WHERE realm_id='{realm_a}' AND text='响应丢失后重试'") == "1",
                "lost-response request did not commit exactly once")
        status, payload, raw = publish(lost_req)
        require(status == 200 and payload.get("replayed") is True
                and payload["announcement"]["id"] == lost_ann, f"lost-response replay mismatch: {status} {raw[:400]!r}")
        require(psql(container, database,
                     f"SELECT count(*) FROM announcements WHERE realm_id='{realm_a}' AND text='响应丢失后重试'") == "1",
                "lost-response retry duplicated announcement")
        require(psql(container, database,
                     f"SELECT count(*) FROM ops_requests WHERE realm_id='{realm_a}' AND request_id='lost-resp-{suffix}'") == "1",
                "lost-response retry duplicated idempotency row")
        require(psql(container, database, f"SELECT count(*) FROM ops_audit WHERE realm_id='{realm_a}'") == "7",
                "lost-response retry duplicated audit row")
        evidence["response_loss"] = {
            "client_error": client_error, "backend_status": 201, "announcement_id": lost_ann,
            "replay_status": 200, "replay_replayed": True, "proxy_forwarded": proxy.forwarded,
            "proxy_dropped": proxy.dropped,
        }

        # Free one slot and block the announcements table while a publish times out.
        status, payload, raw = http_call(announcement_url + f"/{ann1}/revoke", "POST",
                                         token=token_operator, body={"request_id": "rev-one-" + suffix})
        require(status == 200, f"pre-lock revoke failed: {status} {raw[:300]!r}")
        lock_sleep = 2.5
        lock_started = time.monotonic()
        lock_proc = start_table_lock(container, database, "announcements", lock_sleep)
        lock_req = {"request_id": "lock-to-" + suffix, "text": "锁超时回滚", "kind": "normal", "duration_s": 600}
        timeout_error = timeout_post(announcement_url, token_operator, lock_req, timeout=0.7)
        require(timeout_error != "unexpected-success", "blocked publish unexpectedly succeeded before lock release")
        try:
            lock_proc.wait(timeout=8)
        except subprocess.TimeoutExpired:
            lock_proc.kill()
            lock_proc.wait()
        load_lock_s = round(time.monotonic() - lock_started, 2)
        time.sleep(0.35)
        require(psql(container, database,
                     f"SELECT count(*) FROM announcements WHERE realm_id='{realm_a}' AND text='锁超时回滚'") == "0",
                "timed-out publish committed an announcement")
        require(psql(container, database,
                     f"SELECT count(*) FROM ops_requests WHERE realm_id='{realm_a}' AND request_id='lock-to-{suffix}'") == "0",
                "timed-out publish left an idempotency row")
        require(psql(container, database,
                     f"SELECT count(*) FROM ops_audit WHERE realm_id='{realm_a}' AND request_id='lock-to-{suffix}'") == "0",
                "timed-out publish left an audit row")
        status, payload, raw = publish(lock_req)
        require(status == 201 and payload.get("replayed") is False,
                f"retry after lock rollback failed: {status} {raw[:400]!r}")
        lock_ann = payload["announcement"]["id"]
        status, payload, _ = publish(lock_req)
        require(status == 200 and payload.get("replayed") is True and payload["announcement"]["id"] == lock_ann,
                f"lock retry replay mismatch: {status} {payload}")
        require(psql(container, database,
                     f"SELECT count(*) FROM announcements WHERE realm_id='{realm_a}' AND text='锁超时回滚'") == "1",
                "lock retry duplicated announcement")
        require(psql(container, database, f"SELECT count(*) FROM ops_audit WHERE realm_id='{realm_a}'") == "9",
                "audit count mismatch after lock retry")
        evidence["lock_rollback"] = {
            "timeout_error": timeout_error, "lock_seconds": load_lock_s,
            "announcement_id": lock_ann, "retry_replayed": True,
        }

        # Audit and state views reflect exactly the committed sequence.
        status, payload, raw = ops_call(base_a, "GET", f"/api/v1/ops/realms/{realm_a}/audit?limit=2", token_viewer)
        require(status == 200 and len(payload["audit"]) == 2
                and payload["audit"][0]["action"] == "announcement.publish"
                and payload["audit"][0]["request_id"] == "lock-to-" + suffix,
                f"audit limit/latest mismatch: {status} {raw[:400]!r}")
        status, payload, raw = ops_call(base_a, "GET", f"/api/v1/ops/realms/{realm_a}/audit?limit=50", token_viewer)
        audit_rows = payload["audit"]
        require(status == 200 and len(audit_rows) == 9, f"audit count mismatch: {len(audit_rows)} {raw[:300]!r}")
        require(all(audit_rows[index - 1]["id"] > audit_rows[index]["id"] for index in range(1, len(audit_rows))),
                "audit rows are not newest-first")
        require(all(row["operator_username"] == operator_name for row in audit_rows),
                "audit rows recorded wrong operator")
        require(any(row["action"] == "announcement.revoke" and row["target_id"] == ann2 for row in audit_rows),
                "revoke action missing from audit")
        status, payload, _ = ops_call(base_a, "GET", f"/api/v1/ops/realms/{realm_a}/audit?limit=0", token_viewer)
        require(status == 400 and error_code(payload) == "invalid_limit", f"invalid audit limit accepted: {status}")
        status, payload, _ = ops_call(base_a, "GET", f"/api/v1/ops/realms/{realm_b}/audit", token_viewer)
        require(status == 403 and error_code(payload) == "forbidden_realm",
                f"cross-realm audit read not rejected: {status}")

        status, payload, raw = ops_call(base_a, "GET", f"/api/v1/ops/realms/{realm_a}/state", token_viewer)
        require(status == 200 and len(payload["announcements"]) == 3
                and {item["text"] for item in payload["announcements"]}
                == {"公告四：名额已满", "响应丢失后重试", "锁超时回滚"},
                f"ops state active announcements mismatch: {raw[:400]!r}")
        require(len(payload["definitions"]) == 1 and payload["definitions"][0]["id"] == "event.ash_tide",
                f"ops state definitions mismatch: {payload.get('definitions')}")
        require(payload["realm"]["id"] == realm_a and int(payload["realm"]["map_instances"]) == 1
                and int(payload["realm"]["max_players_per_map"]) == 24, "ops state realm fields mismatch")
        evidence["state_after_announcements"] = {
            "announcements": payload["announcements"], "definitions": payload["definitions"],
        }

        # Event start/stop with idempotent replay, conflicts and realm isolation.
        event_url = base_a + f"/api/v1/ops/realms/{realm_a}/events/event.ash_tide"
        status, payload, _ = ops_call(base_a, "POST", f"/api/v1/ops/realms/{realm_a}/events/event.missing/start",
                                      token_operator, {"request_id": "evt-unknown-" + suffix})
        require(status == 404 and error_code(payload) == "unknown_event",
                f"unknown event start mismatch: {status} {payload}")
        status, payload, _ = http_call(event_url + "/start", "POST", token=token_operator,
                                       body={"request_id": "evt-bad-" + suffix, "duration_s": 10})
        require(status == 400 and error_code(payload) == "invalid_duration",
                f"invalid event duration accepted: {status} {payload}")
        start_req = {"request_id": "evt-start-" + suffix}
        status, payload, raw = http_call(event_url + "/start", "POST", token=token_operator, body=start_req)
        require(status == 200 and payload.get("replayed") is False
                and payload["event"]["status"] == "active" and payload["event"]["revision"] == 1,
                f"event start failed: {status} {raw[:300]!r}")
        status, payload, _ = http_call(event_url + "/start", "POST", token=token_operator, body=start_req)
        require(status == 200 and payload.get("replayed") is True and payload["event"]["revision"] == 1,
                f"event start replay mismatch: {status} {payload}")
        status, payload, _ = http_call(event_url + "/start", "POST", token=token_operator,
                                       body={"request_id": "evt-again-" + suffix})
        require(status == 409 and error_code(payload) == "event_active",
                f"active event start conflict mismatch: {status} {payload}")
        stop_req = {"request_id": "evt-stop-" + suffix}
        status, payload, raw = http_call(event_url + "/stop", "POST", token=token_operator, body=stop_req)
        require(status == 200 and payload.get("replayed") is False
                and payload["event"]["status"] == "stopped" and payload["event"]["revision"] == 2,
                f"event stop failed: {status} {raw[:300]!r}")
        status, payload, _ = http_call(event_url + "/stop", "POST", token=token_operator, body=stop_req)
        require(status == 200 and payload.get("replayed") is True, f"event stop replay mismatch: {status}")
        status, payload, _ = http_call(event_url + "/stop", "POST", token=token_operator,
                                       body={"request_id": "evt-stop2-" + suffix})
        require(status == 409 and error_code(payload) == "event_inactive",
                f"inactive event stop conflict mismatch: {status} {payload}")
        status, payload, raw = http_call(event_url + "/start", "POST", token=token_operator,
                                         body={"request_id": "evt-restart-" + suffix, "duration_s": 180})
        require(status == 200 and payload["event"]["revision"] == 3 and payload["event"]["duration_s"] == 180,
                f"event restart failed: {status} {raw[:300]!r}")
        require(psql(container, database,
                     f"SELECT status||','||revision FROM realm_events WHERE realm_id='{realm_a}' AND event_id='event.ash_tide'") == "active,3",
                "persisted event revision mismatch")
        require(psql(container, database, f"SELECT count(*) FROM realm_events WHERE realm_id='{realm_b}'") == "0",
                "realm A event leaked into realm B")
        require(psql(container, database,
                     f"SELECT count(*) FROM ops_audit WHERE realm_id='{realm_a}' AND action LIKE 'event.%'") == "3",
                "event audit row count mismatch")
        evidence["events"] = {
            "state_revision": 3, "audit_actions": 3, "replay_replayed": True,
            "conflicts": ["event_active", "event_inactive"],
        }

        # Admin-only realm status; account API enforces it for real entry.
        status, payload, raw = http_call(base_b + "/api/v1/characters", "POST", token=player_token,
                                         body={"name": "操作测" + suffix[:3]})
        # The account token was registered on A; sessions are global.
        require(status == 201, f"realm B character create failed: {status} {raw[:300]!r}")
        char_b = payload["character"]["id"]
        status_url = base_b + f"/api/v1/ops/realms/{realm_b}/status"
        status_req = {"request_id": "stat-b-" + suffix, "status": "maintenance"}
        status, payload, raw = http_call(status_url, "POST", token=token_admin, body=status_req)
        require(status == 200 and payload.get("replayed") is False
                and payload.get("previous_status") == "open"
                and payload["realm"]["status"] == "maintenance",
                f"admin status change failed: {status} {raw[:300]!r}")
        status, payload, _ = http_call(status_url, "POST", token=token_admin, body=status_req)
        require(status == 200 and payload.get("replayed") is True and payload.get("previous_status") == "open",
                f"admin status replay mismatch: {status} {payload}")
        require(psql(container, database, f"SELECT status FROM realms WHERE realm_id='{realm_b}'") == "maintenance",
                "realm B maintenance not persisted")
        status, payload, _ = http_call(base_a + "/api/v1/realms")
        entry_b = next(entry for entry in payload["realms"] if entry["id"] == realm_b)
        require(entry_b["status"] == "maintenance", f"catalog did not reflect maintenance: {entry_b}")
        status, payload, _ = http_call(base_b + f"/api/v1/characters/{char_b}/enter", "POST", token=player_token)
        require(status == 503 and error_code(payload) == "realm_closed",
                f"maintenance realm accepted entry: {status} {payload}")
        status, payload, raw = http_call(status_url, "POST", token=token_admin,
                                         body={"request_id": "stat-b2-" + suffix, "status": "open"})
        require(status == 200 and payload.get("previous_status") == "maintenance",
                f"realm status restore failed: {status} {raw[:300]!r}")
        status, payload, raw = http_call(base_b + f"/api/v1/characters/{char_b}/enter", "POST", token=player_token)
        require(status == 200, f"entry after maintenance restore failed: {status} {raw[:300]!r}")
        status, payload, _ = http_call(status_url, "POST", token=token_admin,
                                       body={"request_id": "stat-bad-" + suffix, "status": "closed"})
        require(status == 400 and error_code(payload) == "invalid_status",
                f"invalid realm status accepted: {status} {payload}")
        evidence["realm_status"] = {"previous": "open", "maintenance": "maintenance", "restored": "open"}

        # Settlements listing and validation.
        status, payload, _ = ops_call(base_a, "GET", f"/api/v1/ops/realms/{realm_a}/settlements", token_viewer)
        require(status == 200 and payload["settlements"] == [], f"empty settlements mismatch: {status} {payload}")
        psql(container, database,
             f"INSERT INTO settlement_audit (realm_id, settlement_id, map_id, instance_slot, kind, subject_id, item_id) "
             f"VALUES ('{realm_a}', 'ops-settle-{suffix}', '{MAP_ASHROAD}', 0, 'low_health_retreat', 'char-1', '')")
        status, payload, _ = ops_call(base_a, "GET",
                                      f"/api/v1/ops/realms/{realm_a}/settlements?kind=low_health_retreat", token_viewer)
        require(status == 200 and len(payload["settlements"]) == 1
                and payload["settlements"][0]["subject_id"] == "char-1",
                f"settlement filter mismatch: {status} {payload}")
        status, payload, _ = ops_call(base_a, "GET",
                                      f"/api/v1/ops/realms/{realm_a}/settlements?kind=bad%20kind", token_viewer)
        require(status == 400 and error_code(payload) == "invalid_kind",
                f"invalid settlement kind accepted: {status} {payload}")

        # Logout revokes only that session token.
        status, payload, _ = ops_call(base_a, "POST", "/api/v1/ops/auth/logout", token_viewer)
        require(status == 204, f"ops logout failed: {status}")
        status, payload, _ = ops_call(base_a, "GET", "/api/v1/ops/realms", token_viewer)
        require(status == 401, f"logged-out token still valid: {status}")

        totals = {
            "announcements": psql(container, database, f"SELECT count(*) FROM announcements WHERE realm_id='{realm_a}'"),
            "announcements_active": psql(container, database,
                                         f"SELECT count(*) FROM announcements WHERE realm_id='{realm_a}' AND status='active' AND expires_at>now()"),
            "ops_audit_a": psql(container, database, f"SELECT count(*) FROM ops_audit WHERE realm_id='{realm_a}'"),
            "ops_requests_a": psql(container, database, f"SELECT count(*) FROM ops_requests WHERE realm_id='{realm_a}'"),
            "ops_audit_b": psql(container, database, f"SELECT count(*) FROM ops_audit WHERE realm_id='{realm_b}'"),
            "ops_requests_b": psql(container, database, f"SELECT count(*) FROM ops_requests WHERE realm_id='{realm_b}'"),
        }
        require(totals == {
            "announcements": "6", "announcements_active": "3",
            "ops_audit_a": "12", "ops_requests_a": "12",
            "ops_audit_b": "2", "ops_requests_b": "2",
        }, f"final ops database totals mismatch: {totals}")
        exit_a = server_a.stop()
        exit_b = server_b.stop()
        require(exit_a == 0 and exit_b == 0, f"servers did not stop cleanly: a={exit_a} b={exit_b}")
        evidence["totals"] = totals
        evidence["exit_codes"] = {"a": exit_a, "b": exit_b}
        evidence["audit_actions"] = [row["action"] for row in audit_rows]
        evidence["result"] = "pass"
        write_json(scenario_dir / "summary.json", evidence)
        return evidence
    finally:
        if proxy is not None:
            proxy.close()
        for server in (server_a, server_b):
            if server.proc is not None:
                try:
                    server.kill()
                except Exception:
                    pass


class ClientProcess:
    def __init__(self, args, label: str, output: Path, extra: list[str], script: str):
        self.args = args
        self.label = label
        self.output = output
        self.extra = extra
        self.script = script
        self.env = os.environ.copy()
        self.env.pop("DATABASE_URL", None)
        self.env["GODOT_SILENCE_ROOT_WARNING"] = "1"
        settings = output / "settings"
        settings.mkdir(parents=True, exist_ok=True)
        self.env["MINI_LEGEND_AUDIO_CONFIG"] = str(settings / f"{label}-audio.cfg")
        self.env["MINI_LEGEND_FEEDBACK_CONFIG"] = str(settings / f"{label}-feedback.cfg")
        self.log_path = output / f"{label}.log"
        self.proc: subprocess.Popen | None = None
        self.log_handle = None
        self.godot = shutil.which(args.godot) or str(Path(args.godot))

    def start(self) -> None:
        self.log_handle = self.log_path.open("w", encoding="utf-8")
        self.proc = subprocess.Popen(
            [
                self.godot, "--audio-driver", "Dummy", "--max-fps", "60",
                "--resolution", "960x540", "--rendering-method", "gl_compatibility",
                "--path", str(Path(self.args.project).resolve()), "--script", self.script,
                "--", *self.extra,
            ],
            stdout=self.log_handle, stderr=subprocess.STDOUT, env=self.env, cwd=str(REPO_ROOT),
        )

    def wait(self, timeout: float = 90.0) -> dict:
        if self.proc is None:
            raise ScenarioError(f"{self.label}: client not started")
        try:
            code = self.proc.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.wait(timeout=5)
            raise ScenarioError(f"{self.label}: client timed out\n{self.log_text()[-3000:]}")
        if self.log_handle is not None:
            self.log_handle.close()
            self.log_handle = None
        log = self.log_text()
        if code != 0 or ERROR_RE.search(log):
            raise ScenarioError(f"{self.label}: client failed ({code})\n{log[-3500:]}")
        return {"exit_code": int(code), "log": self.log_path.name}

    def wait_receipt(self, path: Path, description: str, timeout: float = 30.0) -> dict:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if self.proc is not None and self.proc.poll() is not None:
                log = self.log_text()
                detail = ""
                if path.exists():
                    detail = "\n" + path.read_text(encoding="utf-8", errors="replace")[-1500:]
                raise ScenarioError(
                    f"{self.label}: exited ({self.proc.returncode}) while waiting for {description}{detail}\n{log[-2500:]}"
                )
            if path.is_file():
                try:
                    return json.loads(path.read_text(encoding="utf-8"))
                except json.JSONDecodeError:
                    pass
            time.sleep(0.03)
        raise ScenarioError(f"{self.label}: timed out waiting for {description}\n{self.log_text()[-3000:]}")

    def log_text(self) -> str:
        return self.log_path.read_text(encoding="utf-8", errors="replace") if self.log_path.exists() else ""

    def terminate(self) -> None:
        if self.proc is not None and self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=4)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait(timeout=4)
        if self.log_handle is not None:
            self.log_handle.close()
            self.log_handle = None


def scenario_live(args, output: Path, container: str, host: str, port: int) -> dict:
    require(bool(os.environ.get("DISPLAY")), "live scenario requires DISPLAY (run under xvfb-run)")
    live_dir = output / "live"
    if live_dir.exists():
        shutil.rmtree(live_dir)
    shots_dir = live_dir / "shots"
    shots_dir.mkdir(parents=True)
    database = create_scenario_db(container, "live")
    database_url = scenario_db_url(host, port, database)
    suffix = f"{time.time_ns() % 1000000:06d}"
    realm_a = f"realm.p8.live_a_{suffix[:4]}"
    realm_b = f"realm.p8.live_b_{suffix[:4]}"
    server_a = ServerProcess(args, "server-a", live_dir, database_url, realm_a, "晨曦之门")
    server_b = ServerProcess(args, "server-b", live_dir, database_url, realm_b, "暮色港湾")
    client: ClientProcess | None = None
    evidence: dict = {"database": database, "realms": [realm_a, realm_b]}
    try:
        port_a = server_a.start()
        port_b = server_b.start()
        base_a, base_b = server_a.base, server_b.base
        wait_catalog(base_a, {realm_a: base_a, realm_b: base_b})

        admin_name = "p8live_" + suffix[:4]
        opsadmin_create(args, database_url, admin_name, "admin")
        token_admin = ops_login(base_a, admin_name)
        notice_a = "灰烬潮汐将至，击杀怪物经验提升"
        notice_b = "暮色港湾周五凌晨维护"
        urgent_notice = "紧急：灰烬潮汐将提前平息"
        status, payload, raw = ops_call(base_b, "POST", f"/api/v1/ops/realms/{realm_b}/announcements", token_admin, {
            "request_id": "live-notice-b-" + suffix, "text": notice_b, "kind": "normal", "duration_s": 1800,
        })
        require(status == 201, f"realm B notice publish failed: {status} {raw[:300]!r}")
        status, payload, raw = ops_call(base_a, "POST", f"/api/v1/ops/realms/{realm_a}/announcements", token_admin, {
            "request_id": "live-notice-a-" + suffix, "text": notice_a, "kind": "normal", "duration_s": 1800,
        })
        require(status == 201, f"realm A notice publish failed: {status} {raw[:300]!r}")
        status, payload, raw = ops_call(base_a, "POST",
                                        f"/api/v1/ops/realms/{realm_a}/events/event.ash_tide/start", token_admin, {
            "request_id": "live-event-start-" + suffix, "duration_s": 300,
        })
        require(status == 200, f"realm A event start failed: {status} {raw[:300]!r}")
        time.sleep(1.0)

        username = "live_" + suffix
        password = "nightfall-live"
        character = "潮汐猎手"
        extra = [
            "--server-url", base_a,
            f"--server-a-url={base_a}", f"--server-b-url={base_b}",
            f"--username={username}", f"--password={password}", f"--character={character}",
            f"--notice-a={notice_a}", f"--notice-b={notice_b}", f"--urgent-notice={urgent_notice}",
            f"--dir={live_dir}", f"--shots-dir={shots_dir}",
            f"--result={live_dir / 'client-result.json'}",
        ]
        client = ClientProcess(args, "client-live", live_dir, extra, "res://tests/phase8_smoke.gd")
        client.start()

        entered = client.wait_receipt(live_dir / "entered_world.json", "entered_world receipt", 60.0)
        require(entered.get("realm_id") == realm_a, f"entered wrong realm: {entered.get('realm_id')}")
        require(entered.get("map_id") == MAP_ASHROAD, f"entered wrong map: {entered.get('map_id')}")
        require(entered.get("announcement_texts") == [notice_a],
                f"welcome announcement mismatch: {entered.get('announcement_texts')}")
        active_event = entered.get("active_event", {})
        require(active_event.get("id") == "event.ash_tide" and active_event.get("xp_bonus_percent") == 50,
                f"welcome event view mismatch: {active_event}")
        require(any(notice_a in text for text in entered.get("banner_texts", [])),
                f"welcome announcement banner missing: {entered.get('banner_texts')}")
        evidence["entered"] = {
            "realm_id": entered["realm_id"], "map_id": entered["map_id"],
            "active_event": active_event, "announcement_texts": entered["announcement_texts"],
            "banner_texts": entered["banner_texts"],
        }

        # While the Godot client is online, the shared directory reports presence.
        online_observed = None
        deadline = time.monotonic() + 4.0
        while time.monotonic() < deadline:
            status, payload, _ = http_call(base_a + "/api/v1/realms")
            entries = {entry["id"]: entry for entry in payload["realms"]}
            if int(entries[realm_a]["players_online"]) >= 1:
                online_observed = {
                    "realm_a_players_online": int(entries[realm_a]["players_online"]),
                    "realm_b_players_online": int(entries[realm_b]["players_online"]),
                }
                break
            time.sleep(0.1)
        require(online_observed is not None, "directory did not report the live realm A player")
        require(online_observed["realm_b_players_online"] == 0,
                f"realm B presence leaked from realm A client: {online_observed}")
        evidence["online_presence"] = online_observed

        active = client.wait_receipt(live_dir / "event_active.json", "event_active receipt", 45.0)
        first_xp = int(active.get("first_xp_amount", 0))
        require(first_xp in (37, 90), f"active event kill XP not boosted: {first_xp}")
        require(all(int(amount) in (37, 90) for amount in active.get("active_xp_amounts", [])),
                f"active event XP amounts unexpected: {active.get('active_xp_amounts')}")
        evidence["event_active"] = {
            "first_xp_amount": first_xp, "active_xp_amounts": active.get("active_xp_amounts"),
        }

        # Live urgent announcement push while the player is hunting.
        status, payload, raw = ops_call(base_a, "POST", f"/api/v1/ops/realms/{realm_a}/announcements", token_admin, {
            "request_id": "live-urgent-" + suffix, "text": urgent_notice, "kind": "urgent", "duration_s": 1800,
        })
        require(status == 201, f"urgent announcement publish failed: {status} {raw[:300]!r}")
        urgent = client.wait_receipt(live_dir / "urgent_received.json", "urgent_received receipt", 15.0)
        require(set(urgent.get("announcement_texts", [])) == {notice_a, urgent_notice},
                f"urgent announcement texts mismatch: {urgent.get('announcement_texts')}")
        require(any("紧急公告 · " in text and urgent_notice in text for text in urgent.get("banner_texts", [])),
                f"urgent announcement banner missing: {urgent.get('banner_texts')}")
        require(len(urgent.get("active_event", [])) == 1, "active event disappeared before stop")
        evidence["urgent_push"] = {
            "announcement_texts": urgent.get("announcement_texts"),
            "banner_texts": urgent.get("banner_texts"),
        }

        # Stop the event; client sees the end banner and base XP returns.
        status, payload, raw = ops_call(base_a, "POST",
                                        f"/api/v1/ops/realms/{realm_a}/events/event.ash_tide/stop", token_admin, {
                                            "request_id": "live-event-stop-" + suffix,
                                        })
        require(status == 200 and payload["event"]["status"] == "stopped"
                and payload["event"]["revision"] == 2, f"event stop failed: {status} {raw[:300]!r}")
        ended = client.wait_receipt(live_dir / "event_ended.json", "event_ended receipt", 12.0)
        require(ended.get("event_views") == [], f"event chip still active after stop: {ended.get('event_views')}")
        require(any("活动结束 · " in text for text in ended.get("banner_texts", [])),
                f"event end banner missing: {ended.get('banner_texts')}")
        stopped = client.wait_receipt(live_dir / "event_stopped.json", "event_stopped receipt", 40.0)
        stopped_xp = int(stopped.get("stopped_xp_amount", 0))
        require(stopped_xp in (25, 60), f"post-event kill XP still boosted: {stopped_xp}")
        require(all(int(amount) in (25, 60) for amount in stopped.get("post_stop_xp_amounts", [])),
                f"post-event XP amounts unexpected: {stopped.get('post_stop_xp_amounts')}")
        evidence["event_stopped"] = {
            "stopped_xp_amount": stopped_xp,
            "post_stop_xp_amounts": stopped.get("post_stop_xp_amounts"),
            "end_banner_texts": ended.get("banner_texts"),
        }

        # Restart realm A with SIGKILL; the client reconnects and rebuilds the
        # bulletin baseline from the persisted announcements.
        kill_code = server_a.kill()
        require(kill_code != 0, f"server A SIGKILL returned unexpected code {kill_code}")
        time.sleep(0.15)
        restarted_port = server_a.start()
        require(restarted_port == port_a, "restarted realm A changed port")
        reconnected = client.wait_receipt(live_dir / "reconnected.json", "reconnected receipt", 45.0)
        require(int(reconnected.get("recovery_ms", 0)) > 0, "reconnect recovery timing missing")
        require(reconnected.get("old_instance") != reconnected.get("instance_id"),
                "reconnect did not create a new instance")
        require(set(reconnected.get("announcement_texts", [])) == {notice_a, urgent_notice}
                and len(reconnected.get("announcement_texts", [])) == 2,
                f"reconnect bulletin announcements mismatch: {reconnected.get('announcement_texts')}")
        require(reconnected.get("event_views") == [],
                f"reconnect baseline unexpectedly had events: {reconnected.get('event_views')}")
        require(any("紧急公告 · " in text for text in reconnected.get("banner_texts", [])),
                f"reconnect baseline banner missing: {reconnected.get('banner_texts')}")
        evidence["reconnected"] = {
            "recovery_ms": reconnected.get("recovery_ms"),
            "old_instance": reconnected.get("old_instance"),
            "instance_id": reconnected.get("instance_id"),
            "announcement_texts": reconnected.get("announcement_texts"),
            "banner_texts": reconnected.get("banner_texts"),
        }

        process = client.wait(timeout=30.0)
        result_path = live_dir / "client-result.json"
        require(result_path.is_file(), "client result JSON missing")
        client_result = json.loads(result_path.read_text(encoding="utf-8"))
        require(client_result.get("result") == "pass" and not client_result.get("errors"),
                f"client result reported failure: {client_result.get('errors')}")
        notes = client_result.get("notes", {})
        require(notes.get("shots") == REQUIRED_SHOTS,
                f"expected screenshots mismatch: {notes.get('shots')} want {REQUIRED_SHOTS}")
        require(int(notes.get("frame_time", {}).get("count", 0)) > 0, "client frame metrics missing")
        shot_info = {}
        for name in REQUIRED_SHOTS:
            shot_path = shots_dir / f"{name}.png"
            require(shot_path.is_file(), f"missing screenshot {name}.png")
            width, height, size = png_info(shot_path)
            require(width == 960 and height == 540, f"{name}.png size {width}x{height} != 960x540")
            require(size > 2000, f"{name}.png suspiciously small ({size} bytes)")
            shot_info[name] = {"width": width, "height": height, "bytes": size}
        evidence["screenshots"] = shot_info
        evidence["client"] = {
            "process": process, "renderer": client_result.get("renderer"),
            "frame_time": notes.get("frame_time"), "draw_calls_by_shot": notes.get("draw_calls_by_shot"),
        }

        # PostgreSQL state after the live flow.
        announcement_rows = psql(
            container, database,
            "SELECT realm_id||':'||status||':'||count(*) FROM announcements GROUP BY realm_id, status ORDER BY 1",
        ).splitlines()
        require(announcement_rows == [f"{realm_a}:active:2", f"{realm_b}:active:1"],
                f"announcement rows after live mismatch: {announcement_rows}")
        event_row = psql(container, database,
                         f"SELECT status||','||revision FROM realm_events WHERE realm_id='{realm_a}' AND event_id='event.ash_tide'")
        require(event_row == "stopped,2", f"event row after live mismatch: {event_row}")
        require(psql(container, database, f"SELECT count(*) FROM realm_events WHERE realm_id='{realm_b}'") == "0",
                "realm A event leaked into realm B feed")
        audit_a = psql(container, database,
                       f"SELECT action||':'||count(*) FROM ops_audit WHERE realm_id='{realm_a}' GROUP BY action ORDER BY 1")
        require(set(audit_a.splitlines()) == {
            "announcement.publish:2", "event.start:1", "event.stop:1",
        }, f"realm A audit after live mismatch: {audit_a}")
        require(psql(container, database, f"SELECT count(*) FROM ops_audit WHERE realm_id='{realm_b}'") == "1",
                "realm B audit after live mismatch")
        require(psql(container, database, "SELECT count(*) FROM ops_requests") == "5",
                "live scenario ops request count mismatch (expected 5)")
        chars_a = psql(container, database,
                       f"SELECT count(*) FROM characters c JOIN accounts a ON a.account_id=c.account_id "
                       f"WHERE c.realm_id='{realm_a}' AND a.username='{username}'")
        chars_b = psql(container, database,
                       f"SELECT count(*) FROM characters c JOIN accounts a ON a.account_id=c.account_id "
                       f"WHERE c.realm_id='{realm_b}' AND a.username='{username}'")
        require(chars_a == "1" and chars_b == "0", f"live character realm scope mismatch: a={chars_a} b={chars_b}")
        evidence["database_checks"] = {
            "announcements": announcement_rows, "event": event_row,
            "audit_a": audit_a.splitlines(), "ops_requests": 5, "characters": {"realm_a": 1, "realm_b": 0},
        }
        exit_a = server_a.stop()
        exit_b = server_b.stop()
        require(exit_a == 0 and exit_b == 0, f"live servers did not stop cleanly: a={exit_a} b={exit_b}")
        for label, server in (("a", server_a), ("b", server_b)):
            require("panic:" not in server.log_text(), f"server {label} log contains panic")
        evidence["exit_codes"] = {"a": exit_a, "b": exit_b}
        evidence["server_restart"] = {
            "kill_code": kill_code, "restart_port_same": True,
        }
        evidence["result"] = "pass"
        write_json(live_dir / "summary.json", evidence)
        return evidence
    finally:
        if client is not None:
            client.terminate()
        for server in (server_a, server_b):
            if server.proc is not None:
                try:
                    server.kill()
                except Exception:
                    pass


def apply_v7_migrations(container: str, database: str) -> None:
    psql(container, database,
         "CREATE TABLE schema_migrations (version INTEGER PRIMARY KEY, "
         "applied_at TIMESTAMPTZ NOT NULL DEFAULT now())")
    for version, filename in enumerate(MIGRATION_FILES, 1):
        path = MIGRATIONS_DIR / filename
        require(path.is_file(), f"migration file missing: {path}")
        psql_file(container, database, path)
        psql(container, database, f"INSERT INTO schema_migrations(version) VALUES ({version})")


def scenario_release(args, output: Path, container: str, host: str, port: int) -> dict:
    scenario_dir = output / "release"
    if scenario_dir.exists():
        shutil.rmtree(scenario_dir)
    scenario_dir.mkdir(parents=True)
    database = create_scenario_db(container, "release")
    database_url = scenario_db_url(host, port, database)
    realm_id = "realm.legacy"
    map_id = MAP_ASHROAD
    content_version = load_content_version(args)
    evidence: dict = {"database": database, "realm_id": realm_id}
    server: ServerProcess | None = None
    restored_server: ServerProcess | None = None
    try:
        setup_started = time.monotonic()
        apply_v7_migrations(container, database)
        salt = bytes.fromhex("00112233445566778899aabbccddeeff")
        password_hash = hashlib.pbkdf2_hmac("sha256", b"nightfall-legacy", salt, 1000, 32).hex()
        resume_hash = hashlib.sha256(b"legacy-resume-token").hexdigest()
        account_id = "11111111-1111-4111-8111-111111111111"
        psql(container, database, f"""
            INSERT INTO accounts (account_id, username, password_hash, password_salt, password_iterations)
            VALUES ('{account_id}', 'legacy_keeper', decode('{password_hash}', 'hex'),
                    decode('{salt.hex()}', 'hex'), 1000);
            INSERT INTO characters
                (realm_id, character_id, resume_token_hash, map_id, position_x, position_z, revision,
                 combat_state, progress_state, quest_state, account_id, name, name_key)
            VALUES ('{realm_id}', 'legacy-char-001', decode('{resume_hash}', 'hex'),
                    '{map_id}', 0.0, 0.0, 5, NULL, '{{"level":3,"xp":10}}'::jsonb, NULL,
                    '{account_id}', '旧夜行者', '旧夜行者');
            INSERT INTO position_checkpoints
                (realm_id, character_id, operation_id, expected_revision, position_x, position_z,
                 committed_revision, combat_state, progress_state, quest_state, map_id)
            VALUES ('{realm_id}', 'legacy-char-001', 'legacy-op-1', 4, 0.0, 0.0, 5,
                    NULL, '{{"level":3}}'::jsonb, NULL, '{map_id}');
            INSERT INTO world_ownership (realm_id, map_id, instance_slot, epoch)
            VALUES ('{realm_id}', '{map_id}', 0, 7);
            INSERT INTO settlement_audit
                (realm_id, settlement_id, map_id, instance_slot, kind, subject_id, target_id, detail)
            VALUES ('{realm_id}', 'legacy-settle-1', '{map_id}', 0, 'portal_transfer',
                    'legacy-char-001', '{MAP_SANCTUM}', '{{"portal":"portal.legacy"}}'::jsonb);
        """)

        def legacy_snapshot(db: str) -> dict:
            return {
                "schema": psql(container, db, "SELECT COALESCE(max(version), 0) FROM schema_migrations"),
                "account": psql(container, db,
                                "SELECT username||'|'||password_iterations FROM accounts WHERE username='legacy_keeper'"),
                "character": psql(container, db,
                                  "SELECT character_id||'|'||name||'|'||map_id||'|'||revision||'|'||"
                                  "(progress_state->>'level') FROM characters WHERE character_id='legacy-char-001'"),
                "checkpoint": psql(container, db,
                                   "SELECT map_id||'|'||committed_revision FROM position_checkpoints "
                                   "WHERE character_id='legacy-char-001'"),
                "settlement": psql(container, db, "SELECT count(*) FROM settlement_audit"),
                "ownership_epoch": psql(container, db,
                                        f"SELECT epoch FROM world_ownership WHERE realm_id='{realm_id}' AND map_id='{map_id}'"),
                "realms_table": psql(container, db, "SELECT to_regclass('realms') IS NULL"),
            }

        pre = legacy_snapshot(database)
        require(pre == {
            "schema": "7",
            "account": "legacy_keeper|1000",
            "character": "legacy-char-001|旧夜行者|map.nightfall_ashroad|5|3",
            "checkpoint": "map.nightfall_ashroad|5",
            "settlement": "1",
            "ownership_epoch": "7",
            "realms_table": "t",
        }, f"v7 seed snapshot mismatch: {pre}")
        evidence["pre_upgrade"] = pre

        backup_v7 = scenario_dir / "backup-v7.sql"
        pg_dump(container, database, backup_v7)
        require(backup_v7.stat().st_size > 1000, "v7 backup is empty")
        evidence["backup_v7"] = {
            "bytes": backup_v7.stat().st_size, "sha256": sha256_file(backup_v7),
        }

        # New v8 server upgrades v7 automatically on startup.
        upgraded_port = free_port()
        server = ServerProcess(args, "server-upgraded", scenario_dir, database_url, realm_id, "旧世边城",
                               instances=1, port=upgraded_port)
        upgrade_started = time.monotonic()
        port_upgraded = server.start()
        upgrade_s = round(time.monotonic() - upgrade_started, 2)
        base_upgraded = server.base
        versions = psql(container, database,
                        "SELECT string_agg(version::text, ',' ORDER BY version) FROM schema_migrations")
        require(versions == "1,2,3,4,5,6,7,8", f"schema versions after upgrade mismatch: {versions}")
        new_tables = psql(container, database,
                          "SELECT string_agg(table_name, ',' ORDER BY table_name) FROM information_schema.tables "
                          "WHERE table_schema='public' AND table_name IN "
                          "('announcements','ops_accounts','ops_audit','ops_realm_grants','ops_requests',"
                          "'ops_sessions','realm_events','realms')")
        require(set(new_tables.split(",")) == {
            "announcements", "ops_accounts", "ops_audit", "ops_realm_grants", "ops_requests",
            "ops_sessions", "realm_events", "realms",
        }, f"v8 tables missing: {new_tables}")
        post = legacy_snapshot(database)
        require(post["schema"] == "8", f"post-upgrade schema mismatch: {post}")
        for key in ("account", "character", "checkpoint", "settlement"):
            require(post[key] == pre[key], f"legacy row {key} changed during upgrade: {pre[key]} -> {post[key]}")
        require(post["ownership_epoch"] == "8",
                f"server did not establish ownership epoch after upgrade: {post['ownership_epoch']}")
        require(post["realms_table"] == "f", "realms table still absent after upgrade")
        realm_row = psql(container, database,
                         f"SELECT status||'|'||api_base||'|'||map_id||'|'||content_version||'|'||map_instances "
                         f"FROM realms WHERE realm_id='{realm_id}'")
        require(realm_row == f"open|{base_upgraded}|{map_id}|{content_version}|1",
                f"upgraded realm registration mismatch: {realm_row}")
        evidence["upgrade"] = {
            "seconds": upgrade_s, "schema_versions": versions, "new_tables": new_tables.split(","),
            "legacy": post, "realm_row": realm_row,
        }

        # Seeded legacy account and character are served by the upgraded server.
        status, payload, raw = http_call(base_upgraded + "/api/v1/auth/login", "POST",
                                         body={"username": "legacy_keeper", "password": "nightfall-legacy"})
        require(status == 200, f"legacy login after upgrade failed: {status} {raw[:300]!r}")
        legacy_token = payload["session"]["token"]
        status, payload, raw = http_call(base_upgraded + "/api/v1/characters", "GET", token=legacy_token)
        characters = (payload or {}).get("characters", [])
        require(status == 200 and payload.get("realm_id") == realm_id and len(characters) == 1
                and characters[0]["id"] == "legacy-char-001" and characters[0]["name"] == "旧夜行者"
                and int(characters[0]["level"]) == 3,
                f"legacy character after upgrade mismatch: {status} {raw[:400]!r}")
        evidence["legacy_login"] = {"realm_id": payload["realm_id"], "character": characters[0]}

        # Provision ops on the upgraded database and exercise audited mutations.
        legacy_ops = opsadmin_create(args, database_url, "legacy_ops", "operator", [realm_id])
        ops_token = ops_login(base_upgraded, legacy_ops["username"])
        status, payload, raw = ops_call(base_upgraded, "POST",
                                        f"/api/v1/ops/realms/{realm_id}/announcements", ops_token, {
                                            "request_id": "release-ann-1", "text": "旧区升级成功公告",
                                            "kind": "normal", "duration_s": 600,
                                        })
        require(status == 201, f"upgraded ops publish failed: {status} {raw[:300]!r}")
        announce_id = payload["announcement"]["id"]
        status, payload, raw = ops_call(base_upgraded, "POST",
                                        f"/api/v1/ops/realms/{realm_id}/events/event.ash_tide/start", ops_token, {
                                            "request_id": "release-evt-1", "duration_s": 180,
                                        })
        require(status == 200 and payload["event"]["revision"] == 1,
                f"upgraded ops event start failed: {status} {raw[:300]!r}")
        status, payload, _ = ops_call(base_upgraded, "GET",
                                      f"/api/v1/ops/realms/{realm_id}/state", ops_token)
        require(status == 200 and len(payload["announcements"]) == 1
                and payload["announcements"][0]["id"] == announce_id
                and len(payload["events"]) == 1 and payload["events"][0]["event_id"] == "event.ash_tide"
                and payload["events"][0]["active"] is True,
                f"upgraded ops state mismatch: {payload}")
        require(psql(container, database, "SELECT count(*) FROM ops_audit") == "2"
                and psql(container, database, "SELECT count(*) FROM ops_requests") == "2",
                "upgraded ops audit/request rows mismatch")
        evidence["upgraded_ops"] = {
            "operator": legacy_ops, "announcement_id": announce_id,
            "audit_actions": psql(container, database,
                                  "SELECT string_agg(action, ',' ORDER BY audit_id) FROM ops_audit").split(","),
        }

        # Restart idempotence: migrations are not re-applied, state persists.
        code = server.stop()
        require(code == 0, f"upgraded server did not stop cleanly: {code}")
        port_again = server.start()
        require(port_again == upgraded_port, "upgraded server restart changed port")
        require(psql(container, database,
                     "SELECT string_agg(version::text, ',' ORDER BY version) FROM schema_migrations")
                == "1,2,3,4,5,6,7,8", "schema versions changed on restart")
        status, payload, _ = http_call(base_upgraded + f"/api/v1/realms/{realm_id}/announcements")
        require(status == 200 and len(payload["announcements"]) == 1
                and payload["announcements"][0]["id"] == announce_id,
                "announcement did not persist across upgrade server restart")
        status, payload, _ = ops_call(base_upgraded, "GET",
                                      f"/api/v1/ops/realms/{realm_id}/audit?limit=10", ops_token)
        require(status == 200 and len(payload["audit"]) == 2,
                "ops session/audit did not persist across restart")
        require(psql(container, database, "SELECT count(*) FROM ops_requests") == "2",
                "ops requests changed on restart")
        require(psql(container, database,
                     f"SELECT epoch FROM world_ownership WHERE realm_id='{realm_id}' AND map_id='{map_id}'") == "9",
                "ownership epoch did not advance on restart")
        require(server.stop() == 0, "upgraded server second stop failed")
        server = None
        evidence["restart_idempotence"] = {"schema_versions": "1..8", "audit_rows": 2, "epoch": 9}

        backup_v8 = scenario_dir / "backup-v8.sql"
        pg_dump(container, database, backup_v8)
        require(backup_v8.stat().st_size > 1000, "v8 backup is empty")
        evidence["backup_v8"] = {
            "bytes": backup_v8.stat().st_size, "sha256": sha256_file(backup_v8),
        }

        # Restore the v8 backup into a fresh database and serve it again.
        restore_db = create_scenario_db(container, "restore")
        pg_restore_file(container, restore_db, backup_v8)
        restored = legacy_snapshot(restore_db)
        require(restored["schema"] == "8" and restored["account"] == pre["account"]
                and restored["character"] == pre["character"] and restored["checkpoint"] == pre["checkpoint"]
                and restored["settlement"] == pre["settlement"], f"restored legacy rows mismatch: {restored}")
        require(psql(container, restore_db, "SELECT count(*) FROM announcements") == "1"
                and psql(container, restore_db, "SELECT count(*) FROM ops_audit") == "2"
                and psql(container, restore_db, "SELECT count(*) FROM ops_requests") == "2"
                and psql(container, restore_db, "SELECT count(*) FROM ops_accounts") == "1"
                and psql(container, restore_db, "SELECT count(*) FROM realms") == "1",
                "restored ops/realm rows mismatch")
        restored_port = free_port()
        restored_server = ServerProcess(args, "server-restored", scenario_dir,
                                        scenario_db_url(host, port, restore_db), realm_id, "旧世边城",
                                        instances=1, port=restored_port)
        restored_server.start()
        base_restored = restored_server.base
        status, payload, raw = http_call(base_restored + "/api/v1/auth/login", "POST",
                                         body={"username": "legacy_keeper", "password": "nightfall-legacy"})
        require(status == 200, f"restored legacy login failed: {status} {raw[:300]!r}")
        restored_token = payload["session"]["token"]
        status, payload, _ = http_call(base_restored + "/api/v1/characters", "GET", token=restored_token)
        require(status == 200 and len(payload["characters"]) == 1
                and payload["characters"][0]["id"] == "legacy-char-001",
                "restored legacy character list mismatch")
        status, payload, _ = http_call(base_restored + f"/api/v1/realms/{realm_id}/announcements")
        require(status == 200 and len(payload["announcements"]) == 1
                and payload["announcements"][0]["id"] == announce_id,
                "restored announcement mismatch")
        status, payload, _ = ops_call(base_restored, "GET",
                                      f"/api/v1/ops/realms/{realm_id}/state", ops_token)
        require(status == 200 and len(payload["announcements"]) == 1
                and len(payload["events"]) == 1 and payload["events"][0]["active"] is True,
                f"restored ops state/session mismatch: {payload}")
        require(psql(container, restore_db,
                     f"SELECT epoch FROM world_ownership WHERE realm_id='{realm_id}' AND map_id='{map_id}'") == "10",
                "restored world ownership epoch mismatch")
        require(restored_server.stop() == 0, "restored server did not stop cleanly")
        restored_server = None
        evidence["restore"] = {
            "database": restore_db, "port": restored_port, "legacy": restored,
            "announcement_id": announce_id, "ops_session_persisted": True,
        }

        # A database from a newer schema version must be refused at startup.
        guard_db = create_scenario_db(container, "guard")
        pg_restore_file(container, guard_db, backup_v8)
        psql(container, guard_db, "INSERT INTO schema_migrations(version) VALUES (9)")
        guard_log = scenario_dir / "server-guard.log"
        guard_port = free_port()
        env = os.environ.copy()
        env["DATABASE_URL"] = scenario_db_url(host, port, guard_db)
        with guard_log.open("w", encoding="utf-8") as handle:
            guard_proc = subprocess.Popen(
                [
                    str(Path(args.server).resolve()), "-addr", f"{HOST}:{guard_port}",
                    "-content", str(Path(args.content).resolve()),
                    "-map", map_id, "-maps", f"{map_id},{MAP_SANCTUM}", "-instances", "1",
                    "-realm-id", realm_id, "-realm-name", "旧世边城",
                ],
                stdout=handle, stderr=subprocess.STDOUT, env=env, cwd=str(REPO_ROOT),
            )
            try:
                guard_code = guard_proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                guard_proc.kill()
                guard_proc.wait()
                raise ScenarioError("server accepted a database from a newer schema version")
        guard_text = guard_log.read_text(encoding="utf-8", errors="replace")
        require(guard_code != 0 and "newer than this server" in guard_text,
                f"newer-schema guard did not fail as expected ({guard_code}): {guard_text[-1500:]}")
        require(psql(container, guard_db, "SELECT max(version) FROM schema_migrations") == "9",
                "newer-schema guard modified schema_migrations")
        evidence["newer_schema_guard"] = {"exit_code": int(guard_code), "error": "newer than this server"}
        evidence["setup_seconds"] = round(time.monotonic() - setup_started, 2)
        evidence["result"] = "pass"
        write_json(scenario_dir / "summary.json", evidence)
        return evidence
    finally:
        for active in (server, restored_server):
            if active is not None and active.proc is not None:
                try:
                    active.kill()
                except Exception:
                    pass


def scenario_capacity(args, output: Path, container: str, host: str, port: int) -> dict:
    capacity_dir = output / "capacity"
    if capacity_dir.exists():
        shutil.rmtree(capacity_dir)
    capacity_dir.mkdir(parents=True)
    database = create_scenario_db(container, "capacity")
    database_url = scenario_db_url(host, port, database)
    suffix = f"{time.time_ns() % 1000000:06d}"
    realm_a = f"realm.p8.cap_a_{suffix[:4]}"
    realm_b = f"realm.p8.cap_b_{suffix[:4]}"
    sessions = 25
    instances = 2
    evidence: dict = {"database": database, "realms": [realm_a, realm_b], "sessions_per_realm": sessions, "instances": instances}
    processes = []
    handles = []
    try:
        env = os.environ.copy()
        env.pop("DATABASE_URL", None)

        def load_command(realm_id: str, realm_name: str, prefix: str, report_path: Path) -> list[str]:
            return [
                str(Path(args.worldload).resolve()),
                "-server", str(Path(args.server).resolve()),
                "-content", str(Path(args.content).resolve()),
                "-database-url", database_url,
                "-sessions", str(sessions), "-instances", str(instances),
                "-map", MAP_ASHROAD, "-accounts", "-pattern", "auto",
                "-warmup", "2s", "-duration", "8s",
                "-realm-id", realm_id, "-realm-name", realm_name,
                "-account-prefix", prefix,
                "-output", str(report_path.resolve()),
            ]

        reports = {"a": capacity_dir / "realm-a.json", "b": capacity_dir / "realm-b.json"}
        commands = {
            "a": load_command(realm_a, "容量甲", "capa", reports["a"]),
            "b": load_command(realm_b, "容量乙", "capb", reports["b"]),
        }
        for key in ("a", "b"):
            log_path = capacity_dir / f"worldload-{key}.log"
            handle = log_path.open("w", encoding="utf-8")
            handles.append(handle)
            proc = subprocess.Popen(
                commands[key], stdout=handle, stderr=subprocess.STDOUT,
                env=env, cwd=str(REPO_ROOT),
            )
            processes.append((key, proc))
        started = time.monotonic()
        deadline = started + 180
        max_online = 0
        both_open_seen = False
        samples = 0
        while any(proc.poll() is None for _, proc in processes):
            if time.monotonic() > deadline:
                for _, proc in processes:
                    if proc.poll() is None:
                        proc.kill()
                raise ScenarioError("capacity worldload processes timed out")
            try:
                raw = psql(
                    container, database,
                    f"SELECT realm_id||'|'||status||'|'||players_online FROM realms "
                    f"WHERE realm_id IN ('{realm_a}','{realm_b}') ORDER BY realm_id",
                )
            except ScenarioError:
                raw = ""
            rows = {}
            for line in raw.splitlines():
                parts = line.split("|")
                if len(parts) == 3:
                    rows[parts[0]] = (parts[1], int(parts[2]))
            if realm_a in rows and realm_b in rows and rows[realm_a][0] == "open" and rows[realm_b][0] == "open":
                both_open_seen = True
                online = rows[realm_a][1] + rows[realm_b][1]
                max_online = max(max_online, online)
                samples += 1
            time.sleep(0.25)
        results = {}
        for key, proc in processes:
            code = proc.wait(timeout=10)
            stdout = (capacity_dir / f"worldload-{key}.log").read_text(encoding="utf-8", errors="replace")
            results[key] = {"exit_code": int(code), "log": stdout}
            require(code == 0, f"worldload {key} failed ({code}):\n{stdout[-2500:]}")
        for handle in handles:
            handle.close()
        handles.clear()
        evidence["load_seconds"] = round(time.monotonic() - started, 2)
        require(both_open_seen and samples > 0, "capacity load never had both realms registered open")
        require(max_online >= sessions * 2, f"directory never observed all load players (max {max_online})")
        evidence["online_presence"] = {
            "max_players_online_sum": max_online, "samples": samples,
            "expected_total_sessions": sessions * 2,
        }

        parsed = {}
        for key, realm_id, label in (("a", realm_a, "容量甲"), ("b", realm_b, "容量乙")):
            report_path = reports[key]
            require(report_path.is_file(), f"worldload {key} did not write report")
            report = json.loads(report_path.read_text(encoding="utf-8"))
            parsed[key] = report
            require(report.get("persistence") == "postgres" and report.get("accounts") is True
                    and report.get("pattern") == "auto", f"load {key} mode mismatch: {report}")
            require(report.get("realm_id") == realm_id and int(report.get("instances", 0)) == instances,
                    f"load {key} realm/instances mismatch")
            require(int(report.get("sessions", 0)) == sessions and int(report.get("requested", 0)) == sessions
                    and not report.get("rejected"), f"load {key} sessions/rejections mismatch: {report.get('rejected')}")
            slots = {str(k): int(v) for k, v in report.get("instance_slots", {}).items()}
            require(len(slots) == instances and sum(slots.values()) == sessions
                    and all(0 < count <= 24 for count in slots.values()),
                    f"load {key} slot distribution mismatch: {slots}")
            server = report.get("server", {})
            tick = server.get("tick", {})
            require(server.get("shutdown_clean") is True, f"load {key} server did not stop cleanly")
            require(tick.get("p95_ms", 999) <= 25.0 and tick.get("p99_ms", 999) <= 45.0,
                    f"load {key} tick budget exceeded: {tick}")
            snapshots = report.get("snapshots", {})
            interval = snapshots.get("interval_ms", {})
            downstream = snapshots.get("downstream_kib_s", {})
            require(int(snapshots.get("received", 0)) > 0, f"load {key} received no snapshots")
            require(downstream.get("p95", 999) <= 100.0,
                    f"load {key} dense auto downstream p95 exceeded 100 KiB/s: {downstream}")
            require(interval.get("p95", 9999) <= 300.0, f"load {key} snapshot interval p95 excessive: {interval}")
            checkpoints = server.get("checkpoints", {})
            require(isinstance(checkpoints, dict) and int(checkpoints.get("queued", 0)) > 0
                    and int(checkpoints.get("failed", 0)) == 0,
                    f"load {key} checkpoint metrics mismatch: {checkpoints}")
            auto = report.get("auto", {})
            require(int(auto.get("auto_events_enabled", 0)) >= sessions,
                    f"load {key} not every session enabled auto: {auto}")
            require(int(auto.get("skill_swings", 0)) > 10 and int(auto.get("kills", 0)) > 0
                    and int(auto.get("pickups", 0)) > 0,
                    f"load {key} auto combat did not progress: {auto}")
            require(int(auto.get("clients_with_kill", 0)) > 0 and int(auto.get("clients_with_pickup", 0)) > 0,
                    f"load {key} had no active auto hunters: {auto}")
            evidence[key] = {
                "report": report_path.name, "realm_id": realm_id, "display_name": label,
                "slots": slots, "tick": tick, "snapshots": {
                    "received": snapshots.get("received"), "interval_ms": interval,
                    "downstream_kib_s": downstream, "bytes": snapshots.get("bytes"),
                    "breakdown_mean_bytes": snapshots.get("breakdown_mean_bytes"),
                },
                "auto": auto, "checkpoints": checkpoints,
                "peak_rss_kib": server.get("peak_rss_kib"),
                "cpu_seconds_measure": server.get("cpu_seconds_measure"),
                "server_log_tail": server.get("log", [])[-5:],
            }

        expected_version = load_content_version(args)
        realm_db_rows = psql(
            container, database,
            f"SELECT realm_id||'|'||status||'|'||map_instances||'|'||max_players_per_map||'|'||content_version "
            f"FROM realms WHERE realm_id IN ('{realm_a}','{realm_b}') ORDER BY realm_id",
        ).splitlines()
        require(len(realm_db_rows) == 2, f"capacity realms rows mismatch: {realm_db_rows}")
        for row in realm_db_rows:
            realm_id, status, map_instances, max_players, version = row.split("|")
            require(status == "open" and int(map_instances) == instances and int(max_players) == 24
                    and version == expected_version, f"capacity realm row mismatch: {row}")
        char_counts = psql(
            container, database,
            f"SELECT realm_id||'='||count(*) FROM characters WHERE realm_id IN ('{realm_a}','{realm_b}') GROUP BY realm_id ORDER BY realm_id",
        ).splitlines()
        require(char_counts == [f"{realm_a}={sessions}", f"{realm_b}={sessions}"],
                f"stored characters per realm mismatch: {char_counts}")
        checkpoint_counts = psql(
            container, database,
            f"SELECT realm_id||'='||count(*) FROM position_checkpoints WHERE realm_id IN ('{realm_a}','{realm_b}') GROUP BY realm_id ORDER BY realm_id",
        ).splitlines()
        require(len(checkpoint_counts) == 2 and all(int(line.split("=")[1]) > 0 for line in checkpoint_counts),
                f"checkpoint rows per realm missing: {checkpoint_counts}")
        ticket_counts = psql(
            container, database,
            f"SELECT realm_id||'='||count(*) FROM world_tickets WHERE realm_id IN ('{realm_a}','{realm_b}') GROUP BY realm_id ORDER BY realm_id",
        ).splitlines()
        require(all(f"{realm_id}=" in line and int(line.split("=")[1]) >= sessions
                    for line in ticket_counts for realm_id in [line.split("=")[0]]) and len(ticket_counts) == 2,
                f"ticket rows per realm mismatch: {ticket_counts}")
        ownership = psql(
            container, database,
            f"SELECT realm_id||'='||count(*) FROM world_ownership WHERE realm_id IN ('{realm_a}','{realm_b}') "
            f"AND map_id='{MAP_ASHROAD}' GROUP BY realm_id ORDER BY realm_id",
        ).splitlines()
        require(ownership == [f"{realm_a}={instances}", f"{realm_b}={instances}"],
                f"world ownership rows mismatch: {ownership}")
        leaked_ab = psql(
            container, database,
            f"SELECT count(*) FROM characters c JOIN accounts a ON a.account_id=c.account_id "
            f"WHERE c.realm_id='{realm_a}' AND a.username LIKE 'load_capb%'",
        )
        leaked_ba = psql(
            container, database,
            f"SELECT count(*) FROM characters c JOIN accounts a ON a.account_id=c.account_id "
            f"WHERE c.realm_id='{realm_b}' AND a.username LIKE 'load_capa%'",
        )
        require(leaked_ab == "0" and leaked_ba == "0", f"cross-realm account characters leaked: {leaked_ab}/{leaked_ba}")
        for key in ("a", "b"):
            require("panic:" not in "\n".join(parsed[key].get("server", {}).get("log", [])),
                    f"capacity server {key} log contains panic")
        evidence["database_checks"] = {
            "realms": realm_db_rows, "characters": char_counts,
            "checkpoints": checkpoint_counts, "tickets": ticket_counts, "ownership": ownership,
            "leaked_account_characters": {"a_from_b": int(leaked_ab), "b_from_a": int(leaked_ba)},
        }
        evidence["result"] = "pass"
        write_json(capacity_dir / "summary.json", evidence)
        return evidence
    finally:
        for handle in handles:
            try:
                handle.close()
            except Exception:
                pass
        for _, proc in processes:
            if proc.poll() is None:
                proc.kill()
                try:
                    proc.wait(timeout=5)
                except Exception:
                    pass


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--project", required=True)
    parser.add_argument("--server", required=True)
    parser.add_argument("--content", required=True)
    parser.add_argument("--worldload", required=True)
    parser.add_argument("--opsadmin", required=True)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--scenarios", default="realms,ops,live,release,capacity")
    args = parser.parse_args()
    args.output = args.output.resolve()
    args.output.mkdir(parents=True, exist_ok=True)
    args.scenarios = [item.strip() for item in args.scenarios.split(",") if item.strip()]
    for required in ("godot", "project", "server", "content", "worldload", "opsadmin"):
        path = Path(str(getattr(args, required)))
        if required != "godot" and not path.exists():
            print(f"FAIL Phase 8 check: argument --{required} not found: {path}", file=sys.stderr)
            return 1
    args.godot = shutil.which(args.godot) or args.godot
    args.godot_version = subprocess.run([args.godot, "--version"], capture_output=True, text=True).stdout.strip()
    image = os.environ.get("POSTGRES_IMAGE", "postgres:16")
    container = None
    report = {
        "result": "fail",
        "environment": {
            "timestamp_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
            "godot": args.godot_version, "python": platform.python_version(),
            "platform": platform.platform(), "kernel": platform.release(),
            "cpu_count": os.cpu_count(), "postgres_image": image,
            "scenarios": args.scenarios,
        },
        "scenarios": {},
    }
    runners = {
        "realms": scenario_realms,
        "ops": scenario_ops,
        "live": scenario_live,
        "release": scenario_release,
        "capacity": scenario_capacity,
    }
    try:
        container = docker_ok(
            "run", "--detach", "--rm", "--publish", "127.0.0.1::5432",
            "--env", "POSTGRES_PASSWORD=phase1_test_only", image, timeout=60,
        ).stdout.strip()
        deadline = time.monotonic() + 35
        while time.monotonic() < deadline:
            ready = subprocess.run(
                ["docker", "exec", container, "pg_isready", "-h", "127.0.0.1", "-U", "postgres", "-q"],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
            if ready.returncode == 0:
                break
            time.sleep(0.3)
        else:
            raise ScenarioError("temporary PostgreSQL did not become ready")
        addresses = []
        for binding in docker_ok("port", container, "5432").stdout.strip().splitlines():
            host_text, port_text = binding.rsplit(":", 1)
            addresses.append((host_text.strip("[]"), int(port_text)))
        container_ip = docker_ok(
            "inspect", "--format", "{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}", container,
        ).stdout.strip()
        if container_ip:
            addresses.append((container_ip, 5432))
        address = next(((h, p) for h, p in addresses if reachable(h, p)), None)
        if address is None:
            raise ScenarioError("temporary PostgreSQL has no reachable TCP address")
        version = docker_ok("exec", container, "psql", "-XAt", "-U", "postgres", "-c",
                            "SHOW server_version").stdout.strip()
        if not version.startswith("16."):
            raise ScenarioError(f"expected PostgreSQL 16, received {version}")
        report["environment"]["postgres"] = version
        host, port = address
        print(f"Temporary PostgreSQL {version} at {host}:{port}", flush=True)
        for name in args.scenarios:
            if name not in runners:
                raise ScenarioError(f"unknown scenario {name}")
            started = time.monotonic()
            print(f"[phase8-check] {name} ...", flush=True)
            summary = runners[name](args, args.output, container, host, port)
            elapsed = round(time.monotonic() - started, 2)
            report["scenarios"][name] = {
                "result": "pass", "seconds": elapsed, "summary": summary,
            }
            print(f"[phase8-check] {name} PASS ({elapsed}s)", flush=True)
        report["result"] = "pass"
        write_json(args.output / "result.json", report)
        print(f"PASS Phase 8 check: {args.output / 'result.json'}")
        return 0
    except (ScenarioError, OSError, subprocess.CalledProcessError, subprocess.TimeoutExpired, KeyError) as error:
        report["error"] = str(error)
        write_json(args.output / "result.json", report)
        print(f"FAIL Phase 8 check: {error}", file=sys.stderr)
        return 1
    finally:
        if container is not None:
            subprocess.run(["docker", "stop", "--time", "2", container],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


if __name__ == "__main__":
    sys.exit(main())
