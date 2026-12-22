"""Run the Phase 5 shared-realm checks against real Go servers and Godot clients.

Scenarios:
* api       account, session, character and ticket HTTP contracts on a realm
            with three map instances
* online    two Godot clients register through RealmEntry, meet by name, move
            and checkpoint; the Go process is SIGKILLed and restarted; both
            clients auto-resume through fresh tickets; one client process then
            restarts and logs in with the same account to resume its character
* capacity  worldload drives 64 account sessions across three map instances
            (24 players per map) with route movement and PostgreSQL checkpoints
* visual    fixed 960x540 Xvfb capture of the dark-fantasy login and character
            selection screens

Every scenario writes raw logs, JSON receipts, metrics and screenshots under
--output. Exit status is non-zero on any failed check or missing evidence.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

ERROR_RE = re.compile(r"SCRIPT ERROR|^ERROR:|^Parse Error:", re.MULTILINE)
PORT_RE = re.compile(r"listening on 127\.0\.0\.1:(\d+)")


class ScenarioError(RuntimeError):
    pass


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ScenarioError(message)


def docker(*args, capture=False):
    return subprocess.run(["docker", *args], check=True, text=True, capture_output=capture)


def reachable(host: str, port: int) -> bool:
    import socket
    try:
        with socket.create_connection((host, port), timeout=0.3):
            return True
    except OSError:
        return False


async def read_text(path: Path) -> str:
    for _ in range(10):
        try:
            return path.read_text(encoding="utf-8", errors="replace")
        except FileNotFoundError:
            await asyncio.sleep(0.02)
    return ""


async def wait_file(path: Path, description: str, timeout: float = 30.0) -> dict:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if path.is_file():
            try:
                return json.loads(path.read_text(encoding="utf-8"))
            except json.JSONDecodeError:
                pass
        await asyncio.sleep(0.03)
    raise ScenarioError(f"timed out waiting for {description} ({path.name})")


def api_request(base: str, method: str, path: str, token: str = "", body: dict | None = None) -> tuple[int, dict]:
    data = json.dumps(body).encode("utf-8") if body is not None else None
    headers = {"Accept": "application/json"}
    if body is not None:
        headers["Content-Type"] = "application/json"
    if token:
        headers["Authorization"] = "Bearer " + token
    request = urllib.request.Request(base + path, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=8.0) as response:
            raw = response.read()
            return response.status, json.loads(raw) if raw else {}
    except urllib.error.HTTPError as error:
        raw = error.read()
        try:
            parsed = json.loads(raw) if raw else {}
        except json.JSONDecodeError:
            parsed = {}
        return error.code, parsed


def error_code(reply: dict) -> str:
    error = reply.get("error") if isinstance(reply, dict) else None
    return str(error.get("code", "")) if isinstance(error, dict) else ""


def client_env(output: Path, label: str) -> dict:
    env = os.environ.copy()
    env.pop("DATABASE_URL", None)
    env["GODOT_SILENCE_ROOT_WARNING"] = "1"
    settings = output / "settings"
    settings.mkdir(parents=True, exist_ok=True)
    env["MINI_LEGEND_AUDIO_CONFIG"] = str(settings / f"{label}-audio.cfg")
    env["MINI_LEGEND_FEEDBACK_CONFIG"] = str(settings / f"{label}-feedback.cfg")
    return env


class ServerProcess:
    def __init__(self, args, label: str, output: Path, database_url: str, port: int = 0, extra: list[str] | None = None):
        self.args = args
        self.label = label
        self.output = output
        self.database_url = database_url
        self.port = port
        self.extra = extra or []
        self.start_count = 0
        self.log_paths: list[Path] = []
        self.log_path = output / f"{label}.log"
        self.proc: asyncio.subprocess.Process | None = None
        self.log_file = None

    async def start(self) -> int:
        env = os.environ.copy()
        env["DATABASE_URL"] = self.database_url
        self.start_count += 1
        self.log_path = self.output / (
            f"{self.label}.log" if self.start_count == 1 else f"{self.label}-{self.start_count}.log"
        )
        self.log_paths.append(self.log_path)
        self.log_file = self.log_path.open("w", encoding="utf-8")
        self.proc = await asyncio.create_subprocess_exec(
            self.args.server, "-addr", f"127.0.0.1:{self.port}", "-content", self.args.content,
            "-map", "map.nightfall_ashroad", "-instances", str(getattr(self.args, "instances", 3)),
            "-realm-name", "夜色边境", *self.extra,
            stdout=self.log_file, stderr=asyncio.subprocess.STDOUT, env=env,
        )
        deadline = time.monotonic() + 12
        while time.monotonic() < deadline:
            if self.proc.returncode is not None:
                raise ScenarioError(f"{self.label}: server exited early with {self.proc.returncode}")
            text = await read_text(self.log_path)
            match = PORT_RE.search(text)
            if match:
                self.port = int(match.group(1))
                return self.port
            await asyncio.sleep(0.02)
        raise ScenarioError(f"{self.label}: server did not report its listen address")

    async def stop(self, signal_name: str = "SIGTERM") -> int:
        if self.proc is None:
            return 0
        if self.proc.returncode is None:
            if signal_name == "SIGKILL":
                self.proc.kill()
            else:
                self.proc.terminate()
            try:
                await asyncio.wait_for(self.proc.wait(), timeout=8)
            except asyncio.TimeoutError:
                self.proc.kill()
                await self.proc.wait()
        code = self.proc.returncode
        if self.log_file is not None:
            self.log_file.close()
            self.log_file = None
        self.proc = None
        return code

    async def logs(self) -> str:
        parts = []
        for path in self.log_paths:
            parts.append(await read_text(path))
        return "".join(parts)


class ClientProcess:
    def __init__(self, args, label: str, output: Path, extra: list[str], env: dict | None = None):
        self.args = args
        self.label = label
        self.output = output
        self.extra = extra
        self.env = env or client_env(output, label)
        self.log_path = output / f"{label}.log"
        self.proc: asyncio.subprocess.Process | None = None

    async def start(self, windowed: bool = False) -> None:
        mode = [] if windowed else ["--headless"]
        with self.log_path.open("w", encoding="utf-8") as log:
            self.proc = await asyncio.create_subprocess_exec(
                self.args.godot, *mode, "--audio-driver", "Dummy", "--max-fps", "60",
                "--resolution", "960x540", "--rendering-method", "gl_compatibility",
                "--path", self.args.project, "--script", "res://tests/realm_smoke.gd", "--",
                *self.extra,
                stdout=log, stderr=asyncio.subprocess.STDOUT, env=self.env,
            )

    async def wait(self, timeout: float = 45.0) -> dict:
        if self.proc is None:
            raise ScenarioError(f"{self.label}: process not started")
        try:
            code = await asyncio.wait_for(self.proc.wait(), timeout=timeout)
        except asyncio.TimeoutError:
            self.proc.kill()
            await self.proc.wait()
            raise ScenarioError(f"{self.label}: client timed out after {timeout}s\n{await read_text(self.log_path)}")
        log = await read_text(self.log_path)
        if code != 0 or ERROR_RE.search(log):
            raise ScenarioError(f"{self.label}: client failed ({code})\n{log[-2000:]}")
        return {"exit_code": code, "log": self.log_path.name}

    async def terminate(self) -> None:
        if self.proc is not None and self.proc.returncode is None:
            self.proc.terminate()
            try:
                await asyncio.wait_for(self.proc.wait(), timeout=5)
            except asyncio.TimeoutError:
                self.proc.kill()
                await self.proc.wait()


def run_worldload(command: list[str], env: dict) -> dict:
    completed = subprocess.run(command, text=True, capture_output=True, env=env, timeout=180)
    if completed.returncode != 0:
        raise ScenarioError(f"worldload failed ({completed.returncode}):\n{completed.stdout[-2000:]}\n{completed.stderr[-2000:]}")
    return {"stdout": completed.stdout.strip(), "stderr": completed.stderr.strip()}


def psql(container: str, sql: str) -> str:
    return docker("exec", container, "psql", "-XAt", "-U", "postgres", "-c", sql, capture=True).stdout.strip()


async def scenario_api(args, output: Path, database_url: str, container: str) -> dict:
    server = ServerProcess(args, "api-server", output, database_url)
    try:
        port = await server.start()
        base = f"http://127.0.0.1:{port}"
        suffix = f"{time.time_ns() % 1000000:06d}"
        username = f"api_{suffix}"
        password = "nightfall1"
        status, data = await asyncio.to_thread(api_request, base, "GET", "/api/v1/realms")
        require(status == 200 and data["realms"][0]["map_instances"] == 3, "realm catalog mismatch")
        realm = data["realms"][0]
        require(realm["capacity_sessions"] == 72 and realm["max_players_per_map"] == 24, "realm capacity mismatch")
        status, data = await asyncio.to_thread(api_request, base, "POST", "/api/v1/accounts", "", {"username": username, "password": password})
        require(status == 201, f"register failed: {status} {data}")
        token = data["session"]["token"]
        account_id = data["account"]["id"]
        require(len(token) == 64 and len(account_id) == 36, "session/account shape mismatch")
        status, data = await asyncio.to_thread(api_request, base, "POST", "/api/v1/accounts", "", {"username": username.upper(), "password": password})
        require(status == 409 and error_code(data) == "username_taken", "duplicate account was accepted")
        status, data = await asyncio.to_thread(api_request, base, "POST", "/api/v1/auth/login", "", {"username": username, "password": "bad-password"})
        require(status == 401 and error_code(data) == "invalid_credentials", "wrong password was not rejected uniformly")
        status, data = await asyncio.to_thread(api_request, base, "POST", "/api/v1/auth/login", "", {"username": username, "password": password})
        require(status == 200 and data["session"]["token"] != token, "login did not issue a fresh session")
        login_token = data["session"]["token"]
        status, data = await asyncio.to_thread(api_request, base, "GET", "/api/v1/characters", "", None)
        require(status == 401, "character list without session was accepted")
        status, data = await asyncio.to_thread(api_request, base, "POST", "/api/v1/characters", token, {"name": "月色行者"})
        require(status == 201, f"character create failed: {status} {data}")
        character = data["character"]
        require(len(character["id"]) == 36 and character["name"] == "月色行者" and character["level"] == 1, "character shape mismatch")
        status, data = await asyncio.to_thread(api_request, base, "POST", "/api/v1/characters", token, {"name": "月色行者"})
        require(status == 409 and error_code(data) == "character_name_taken", "duplicate character name accepted")
        status, data = await asyncio.to_thread(api_request, base, "POST", "/api/v1/characters", token, {"name": "x"})
        require(status == 400 and error_code(data) == "invalid_character_name", "invalid character name accepted")
        other_user = f"other_{suffix}"
        status, other = await asyncio.to_thread(api_request, base, "POST", "/api/v1/accounts", "", {"username": other_user, "password": password})
        require(status == 201, "second account registration failed")
        other_token = other["session"]["token"]
        status, data = await asyncio.to_thread(api_request, base, "POST", f"/api/v1/characters/{character['id']}/enter", other_token, None)
        require(status == 404 and error_code(data) == "character_not_found", "cross-account enter was allowed")
        status, ticket = await asyncio.to_thread(api_request, base, "POST", f"/api/v1/characters/{character['id']}/enter", token, None)
        require(status == 200 and len(ticket["ticket"]) == 64 and ticket["ws_path"] == "/world?slot=0", "enter ticket mismatch")
        require(ticket["instance_slot"] == 0 and ticket["character"]["name"] == "月色行者", "ticket binding mismatch")
        status, _ = await asyncio.to_thread(api_request, base, "POST", "/api/v1/auth/logout", login_token, None)
        require(status == 204, "logout failed")
        status, data = await asyncio.to_thread(api_request, base, "GET", "/api/v1/characters", login_token, None)
        require(status == 401, "revoked session still worked")
        require("listening on" in await server.logs(), "server log missing listen line")
        await server.stop()
        maintenance = ServerProcess(args, "api-maintenance-server", output, database_url, extra=["-realm-status", "maintenance"])
        try:
            maintenance_port = await maintenance.start()
            maintenance_base = f"http://127.0.0.1:{maintenance_port}"
            status, data = await asyncio.to_thread(api_request, maintenance_base, "GET", "/api/v1/realms")
            require(status == 200 and data["realms"][0]["status"] == "maintenance", "maintenance status missing from catalog")
            status, data = await asyncio.to_thread(api_request, maintenance_base, "POST", "/api/v1/auth/login", "",
                                                   {"username": username, "password": password})
            require(status == 200, f"login during maintenance failed: {status} {data}")
            maint_token = data["session"]["token"]
            status, data = await asyncio.to_thread(api_request, maintenance_base, "POST",
                                                   f"/api/v1/characters/{character['id']}/enter", maint_token, None)
            require(status == 503 and error_code(data) == "realm_closed", f"maintenance enter was not refused: {status} {data}")
            maintenance_exit = await maintenance.stop()
            require(maintenance_exit == 0, "maintenance server did not stop cleanly")
        finally:
            await maintenance.stop()
        # Phase 8 keeps explicit maintenance across restarts, so this Phase 5
        # fixture must reset the shared test realm before later scenarios.
        restore = ServerProcess(args, "api-restore-server", output, database_url, extra=["-realm-status", "open"])
        try:
            restore_port = await restore.start()
            restore_base = f"http://127.0.0.1:{restore_port}"
            status, data = await asyncio.to_thread(api_request, restore_base, "GET", "/api/v1/realms")
            require(status == 200 and data["realms"][0]["status"] == "open",
                    f"realm restore did not return status open: {status} {data}")
            require(await restore.stop() == 0, "realm restore server did not stop cleanly")
        finally:
            await restore.stop()
        return {
            "result": "pass",
            "realm": realm,
            "account_id": account_id,
            "character_id": character["id"],
            "ticket_slot": ticket["instance_slot"],
            "ws_path": ticket["ws_path"],
            "maintenance_enter": "realm_closed",
        }
    finally:
        await server.stop()


async def scenario_online(args, output: Path, database_url: str, container: str) -> dict:
    online_dir = output / "online"
    online_dir.mkdir(parents=True, exist_ok=True)
    # Clear receipts from earlier runs in the same output directory.
    for stale in online_dir.glob("*.json"):
        stale.unlink()
    server = ServerProcess(args, "online-server", online_dir, database_url)
    clients: list[ClientProcess] = []
    try:
        port = await server.start()
        suffix = f"{time.time_ns() % 1000000:06d}"
        user_a, user_b = f"hero_a_{suffix}", f"hero_b_{suffix}"
        password = "nightfall1"
        name_a, name_b = "行者甲", "行者乙"
        server_url = f"http://127.0.0.1:{port}"
        for role, user, character in (("a", user_a, name_a), ("b", user_b, name_b)):
            extra = [
                "--mode=pair", f"--role={role}", f"--server-url={server_url}",
                f"--username={user}", f"--password={password}", f"--character={character}",
                f"--dir={online_dir}", f"--result={online_dir / f'{role}-result.json'}",
            ]
            client = ClientProcess(args, f"client-{role}", online_dir, extra)
            clients.append(client)
            await client.start()
        joined = {}
        for role in ("a", "b"):
            joined[role] = await wait_file(online_dir / f"{role}-joined.json", f"client {role} joined")
        require(joined["a"]["self_id"] != joined["b"]["self_id"], "clients share a character ID")
        for role, name in (("a", name_a), ("b", name_b)):
            require(joined[role]["character_name"] == name, f"{role}: character name mismatch")
            require(joined[role]["player_name"] == name and joined[role]["hud_self_name"] == name, f"{role}: HUD name mismatch")
            require(joined[role]["instance_slot"] == 0, f"{role}: client did not start in shared slot 0")
            require(joined[role]["growth"].get("level") == 1 and joined[role]["growth"].get("equipped") == "starter", f"{role}: starter growth missing")
        require(joined["a"]["instance_id"] == joined["b"]["instance_id"], "clients entered different instances")
        pair = {}
        for role in ("a", "b"):
            pair[role] = await wait_file(online_dir / f"{role}-pair.json", f"client {role} paired")
        moved = {}
        for role in ("a", "b"):
            moved[role] = await wait_file(online_dir / f"{role}-moved.json", f"client {role} moved")
            checkpoint = moved[role]["checkpoint"]
            require(int(checkpoint.get("revision", 0)) > 0, f"{role}: checkpoint revision missing")
            start_x = float(joined[role]["position"][0])
            require(float(moved[role]["position"][0]) > start_x + 0.9, f"{role}: character did not move east")
            require(abs(float(checkpoint["x"]) - float(moved[role]["position"][0])) < 0.02, f"{role}: checkpoint lags position")
        other_of = {"a": "b", "b": "a"}
        for role in ("a", "b"):
            peer_id = joined[other_of[role]]["self_id"]
            peer_view = next((peer for peer in moved[role]["peers"] if peer.get("id") == peer_id), None)
            require(peer_view is not None, f"{role}: peer missing from moved receipt")
            # Clients sample snapshots asynchronously, so peer observations may
            # trail by one or two 20 Hz ticks while moving.
            require(abs(float(peer_view["position"][0]) - float(moved[other_of[role]]["position"][0])) < 0.5,
                    f"{role}: moved peer position diverged from peer's own view")

        old_instance = joined["a"]["instance_id"]
        await server.stop("SIGKILL")
        fault_at = time.monotonic()
        await asyncio.sleep(0.2)
        restarted_port = await server.start()
        require(restarted_port == port, "restarted server moved ports")
        restored = {}
        for role in ("a", "b"):
            restored[role] = await wait_file(online_dir / f"{role}-restored.json", f"client {role} restored", 35.0)
        recovery_ms = round((time.monotonic() - fault_at) * 1000)
        for role, name in (("a", name_a), ("b", name_b)):
            require(restored[role]["self_id"] == joined[role]["self_id"], f"{role}: character ID changed after restart")
            require(restored[role]["character_name"] == name, f"{role}: character name changed after restart")
            require(restored[role]["instance_id"] != old_instance, f"{role}: instance was not replaced")
            saved = moved[role]["checkpoint"]
            position = restored[role]["position"]
            require(abs(float(saved["x"]) - float(position[0])) < 0.16 and abs(float(saved["z"]) - float(position[1])) < 0.16,
                    f"{role}: restored position diverged from checkpoint {position} vs {saved}")
            require(restored[role]["growth"].get("level") == 1, f"{role}: growth lost after restart")
        require(restored["a"]["instance_id"] == restored["b"]["instance_id"], "clients resumed into different instances")

        # Simulate a full client process restart: kill client A and log in again
        # with the same account credentials in a new Godot process.
        await clients[0].terminate()
        move_checkpoint = moved["a"]["checkpoint"]
        resume_extra = [
            "--mode=resume", "--role=a2", f"--server-url={server_url}",
            f"--username={user_a}", f"--password={password}", f"--character={name_a}",
            f"--expected-id={joined['a']['self_id']}", f"--expected-name={name_a}",
            f"--expected-x={move_checkpoint['x']}", f"--expected-z={move_checkpoint['z']}",
            f"--dir={online_dir}", f"--result={online_dir / 'a2-result.json'}",
        ]
        resume = ClientProcess(args, "client-a2", online_dir, resume_extra)
        clients.append(resume)
        await resume.start()
        resumed = await wait_file(online_dir / "resume-done.json", "restarted client resume")
        require(resumed["self_id"] == joined["a"]["self_id"], "resumed client changed character ID")
        require(resumed["character_name"] == name_a and resumed["player_name"] == name_a, "resumed client lost character name")
        require(abs(float(resumed["position"][0]) - float(move_checkpoint["x"])) < 0.16 and
                abs(float(resumed["position"][1]) - float(move_checkpoint["z"])) < 0.16,
                "resumed client did not restore committed position")
        require(resumed["growth"].get("level") == 1 and resumed["growth"].get("equipped") == "starter",
                "resumed client lost growth")
        seen_peer = await wait_file(online_dir / "b-seen-resume.json", "peer observing restarted client", 20.0)
        require(any(peer.get("id") == joined["a"]["self_id"] and peer.get("name") == name_a for peer in seen_peer.get("peers", [])),
                "peer did not see the resumed named character")
        await resume.wait(15.0)
        await clients[1].wait(15.0)
        exit_code = await server.stop()
        require(exit_code == 0 and "world shutdown completed" in await server.logs(), "server did not shut down cleanly")
        for client in clients:
            log = await read_text(client.log_path)
            require(not ERROR_RE.search(log), f"{client.label} log contains errors")
        summary = {
            "result": "pass",
            "accounts": {"a": user_a, "b": user_b},
            "characters": {"a": name_a, "b": name_b},
            "slots": {role: joined[role]["instance_slot"] for role in ("a", "b")},
            "joined": joined,
            "moved": moved,
            "restored": restored,
            "resumed": resumed,
            "restart_to_both_restored_ms": recovery_ms,
        }
        (online_dir / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        return summary
    finally:
        for client in clients:
            await client.terminate()
        await server.stop()


async def scenario_capacity(args, output: Path, database_url: str, container: str) -> dict:
    capacity_dir = output / "capacity"
    capacity_dir.mkdir(parents=True, exist_ok=True)
    report_path = capacity_dir / "realm-load-64.json"
    environment = os.environ.copy()
    environment.pop("DATABASE_URL", None)
    before_probe = subprocess.run(
        ["docker", "exec", container, "psql", "-XAt", "-U", "postgres", "-c", "SELECT count(*) FROM characters"],
        text=True, capture_output=True,
    )
    before_chars = int(before_probe.stdout.strip()) if before_probe.returncode == 0 else 0
    command = [
        str(Path(args.worldload).resolve()),
        "-server", str(Path(args.server).resolve()),
        "-content", str(Path(args.content).resolve()),
        "-database-url", database_url,
        "-sessions", str(args.load_sessions),
        "-instances", "3",
        "-map", "map.nightfall_ashroad",
        "-accounts",
        "-pattern", "loop",
        "-warmup", args.load_warmup,
        "-duration", args.load_duration,
        "-stagger", "350ms",
        "-output", str(report_path.resolve()),
    ]
    result = await asyncio.to_thread(run_worldload, command, environment)
    report = json.loads(report_path.read_text(encoding="utf-8"))
    require(report["accounts"] is True and report["persistence"] == "postgres", "load did not run in account/PostgreSQL mode")
    require(report["sessions"] == args.load_sessions and report["requested"] == args.load_sessions,
            f"expected {args.load_sessions} accepted sessions: {report['sessions']}")
    require(not report.get("rejected"), f"unexpected rejections: {report.get('rejected')}")
    slots = {int(key): value for key, value in report["instance_slots"].items()}
    require(sum(slots.values()) == args.load_sessions, f"slot counts do not sum to sessions: {slots}")
    require(all(1 <= count <= 24 for count in slots.values()), f"a map exceeded 24 players: {slots}")
    require(len(slots) == 3, f"64 sessions did not use three slots: {slots}")
    tick = report["server"]["tick"]
    require(tick["p95_ms"] <= 25.0 and tick["p99_ms"] <= 45.0, f"tick budget exceeded: {tick}")
    downstream = report["snapshots"]["downstream_kib_s"]["p95"]
    require(downstream <= 20.0, f"downstream p95 exceeded 20 KiB/s: {downstream}")
    checkpoints = report["server"].get("checkpoints")
    require(isinstance(checkpoints, dict) and checkpoints["queued"] > 0 and checkpoints["failed"] == 0,
            f"checkpoint metrics missing or failed: {checkpoints}")
    require(report["server"]["shutdown_clean"] is True, "server did not shut down cleanly after load")
    after_chars = int(psql(container, "SELECT count(*) FROM characters"))
    checkpoints_rows = int(psql(container, "SELECT count(*) FROM position_checkpoints"))
    ownership_slots = int(psql(container, "SELECT count(*) FROM world_ownership WHERE map_id = 'map.nightfall_ashroad'"))
    require(after_chars - before_chars >= args.load_sessions, "account sessions did not persist characters")
    require(checkpoints_rows > 0 and ownership_slots >= 3, "PostgreSQL rows missing after load")
    summary = {
        "result": "pass",
        "sessions": report["sessions"],
        "slots": slots,
        "snapshots": report["snapshots"],
        "tick": tick,
        "checkpoints": checkpoints,
        "peak_rss_kib": report["server"]["peak_rss_kib"],
        "cpu_seconds_measure": report["server"]["cpu_seconds_measure"],
        "characters_before": before_chars,
        "characters_after": after_chars,
        "checkpoint_rows": checkpoints_rows,
        "ownership_slots": ownership_slots,
        "stdout": result["stdout"],
    }
    (capacity_dir / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return summary


async def scenario_visual(args, output: Path, database_url: str, container: str) -> dict:
    visual_dir = output / "visual"
    visual_dir.mkdir(parents=True, exist_ok=True)
    shots_dir = visual_dir / "shots"
    shots_dir.mkdir(parents=True, exist_ok=True)
    server = ServerProcess(args, "visual-server", visual_dir, database_url)
    client = None
    try:
        port = await server.start()
        suffix = f"{time.time_ns() % 1000000:06d}"
        extra = [
            "--mode=visual", f"--server-url=http://127.0.0.1:{port}",
            f"--username=art_{suffix}", "--password=nightfall1", f"--character=月下守夜",
            f"--dir={visual_dir}", f"--shots-dir={shots_dir}", f"--result={visual_dir / 'result.json'}",
        ]
        client = ClientProcess(args, "client-visual", visual_dir, extra, env={**client_env(visual_dir, "visual"), "DISPLAY": os.environ.get("DISPLAY", "")})
        if not os.environ.get("DISPLAY"):
            raise ScenarioError("visual scenario requires DISPLAY (run under xvfb-run)")
        await client.start(windowed=True)
        outcome = await client.wait(40.0)
        result = json.loads((visual_dir / "result.json").read_text(encoding="utf-8"))
        require(result.get("result") == "pass", f"visual client failed: {result.get('errors')}")
        for name in ("01_realm_login", "02_realm_characters"):
            image = shots_dir / f"{name}.png"
            require(image.is_file() and image.stat().st_size > 4096, f"missing screenshot {name}")
        exit_code = await server.stop()
        require(exit_code == 0, "visual server did not stop cleanly")
        return {"result": "pass", "shots": sorted(p.name for p in shots_dir.glob("*.png")), "client": outcome, "notes": result.get("notes", {})}
    finally:
        if client is not None:
            await client.terminate()
        await server.stop()


async def run(args, output: Path, container: str, database_url: str) -> dict:
    scenarios = {}
    scenario_list = args.scenarios
    runners = {
        "api": lambda: scenario_api(args, output, database_url, container),
        "online": lambda: scenario_online(args, output, database_url, container),
        "capacity": lambda: scenario_capacity(args, output, database_url, container),
        "visual": lambda: scenario_visual(args, output, database_url, container),
    }
    for name in scenario_list:
        started = time.monotonic()
        print(f"[realm-check] {name} ...", flush=True)
        try:
            result = await runners[name]()
        except Exception as error:  # noqa: BLE001
            print(f"[realm-check] {name} FAIL: {error}", flush=True)
            raise
        result["seconds"] = round(time.monotonic() - started, 2)
        scenarios[name] = result
        print(f"[realm-check] {name} PASS ({result['seconds']}s)", flush=True)
    report = {
        "result": "pass",
        "environment": {
            "timestamp_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
            "godot": args.godot_version,
            "python": platform.python_version(),
            "platform": platform.platform(),
            "kernel": platform.release(),
            "cpu_count": os.cpu_count(),
            "server_instances": args.instances,
        },
        "scenarios": scenarios,
    }
    report_path = output / "result.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--project", required=True)
    parser.add_argument("--server", required=True)
    parser.add_argument("--content", required=True)
    parser.add_argument("--worldload", required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--instances", type=int, default=3)
    parser.add_argument("--load-sessions", type=int, default=64)
    parser.add_argument("--load-warmup", default="15s")
    parser.add_argument("--load-duration", default="15s")
    parser.add_argument("--scenarios", default="api,online,capacity,visual")
    args = parser.parse_args()
    args.godot = shutil.which(args.godot) or args.godot
    args.scenarios = [item.strip() for item in args.scenarios.split(",") if item.strip()]
    args.output = args.output.resolve()
    args.output.mkdir(parents=True, exist_ok=True)
    args.godot_version = subprocess.run([args.godot, "--version"], text=True, capture_output=True).stdout.strip()
    image = os.environ.get("POSTGRES_IMAGE", "postgres:16")
    container = None
    try:
        container = docker(
            "run", "--detach", "--rm", "--publish", "127.0.0.1::5432",
            "--env", "POSTGRES_PASSWORD=phase1_test_only", image, capture=True,
        ).stdout.strip()
        deadline = time.monotonic() + 35
        while time.monotonic() < deadline:
            ready = subprocess.run(["docker", "exec", container, "pg_isready", "-h", "127.0.0.1", "-U", "postgres", "-q"])
            if ready.returncode == 0:
                break
            time.sleep(0.3)
        else:
            raise RuntimeError("temporary PostgreSQL did not become ready")
        bindings = docker("port", container, "5432", capture=True).stdout.strip().splitlines()
        addresses = []
        for binding in bindings:
            host, port = binding.rsplit(":", 1)
            addresses.append((host.strip("[]"), int(port)))
        container_ip = docker("inspect", "--format", "{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}",
                              container, capture=True).stdout.strip()
        if container_ip:
            addresses.append((container_ip, 5432))
        address = next(((host, port) for host, port in addresses if reachable(host, port)), None)
        if address is None:
            raise RuntimeError("temporary PostgreSQL has no reachable TCP address")
        version = docker("exec", container, "psql", "-XAt", "-U", "postgres", "-c",
                         "SHOW server_version", capture=True).stdout.strip()
        if not version.startswith("16."):
            raise RuntimeError(f"expected PostgreSQL 16, received {version}")
        print(f"Temporary PostgreSQL {version}", flush=True)
        host, port = address
        database_url = f"postgres://postgres:phase1_test_only@{host}:{port}/postgres?sslmode=disable"
        report = asyncio.run(run(args, args.output, container, database_url))
        print(f"PASS Phase 5 realm check: {args.output / 'result.json'}")
        return report
    except (OSError, RuntimeError, ScenarioError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        print(f"FAIL Phase 5 realm check: {error}", file=sys.stderr)
        sys.exit(1)
    finally:
        if container is not None:
            subprocess.run(["docker", "stop", "--time", "2", container],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


if __name__ == "__main__":
    main()
