"""Inventory system end-to-end acceptance check against real Go, PostgreSQL and
Godot.

Flow:
1. Boot a temporary PostgreSQL 16 container and the compiled Go world server.
2. Launch the shipped Godot client (`inventory_smoke.gd --phase=initial`):
   register, enter Embermoon City, claim Quartermaster Bran's 17-piece supply
   kit (15 stacked/equipment entries with new markers), open the inventory
   panel, exercise filters/sorting/compare/set projection, equip a 4-piece
   set, verify lock protection, batch-salvage rare/common items with previews
   and two-step confirmation, expand capacity, enhance with double-tap dedupe,
   use a special tome, exercise full-HP denial, split/sort-merge/discard,
   travel to the wilds, take real damage and heal with a potion through the
   UI, return to the city, and capture screenshots + frame/draw-call metrics.
3. Stop the server gracefully, assert the PostgreSQL progress JSONB
   (currencies, bag capacity, stack counts, enhance, idempotency ops log,
   removed salvaged/used instances) and restart the server.
4. Launch the client again (`--phase=resume`) to prove panel/bag/currency/
   enhance state restores from persisted state, plus a low-quality
   (`--quality=low`) pass and screenshot.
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
import uuid
from datetime import datetime, timezone
from pathlib import Path

ERROR_RE = re.compile(r"SCRIPT ERROR|^ERROR:|^Parse Error:", re.MULTILINE)
PORT_RE = re.compile(r"listening on 127\.0\.0\.1:(\d+)")
MAP_IDS = [
    "map.embermoon_city",
    "map.embermoon_wilds",
    "map.bonecrypt_1",
    "map.bonecrypt_2", "map.bonecrypt_3", "map.bonecrypt_4",
    "map.drowned_mire_1",
    "map.drowned_mire_2",
    "map.drowned_mire_3",
    "map.drowned_mire_4",
    "map.cinder_forge_1",
    "map.cinder_forge_2",
    "map.cinder_forge_3",
    "map.cinder_forge_4",
    "map.frostcrow_keep_1",
    "map.frostcrow_keep_2",
    "map.frostcrow_keep_3",
    "map.frostcrow_keep_4",
    "map.abyssal_moonwell_1",
    "map.abyssal_moonwell_2",
    "map.abyssal_moonwell_3",
    "map.abyssal_moonwell_4",
    "map.frostfall_outpost",
]
INITIAL_SHOTS = [
    "00_city_start",
    "01_supply_dialogue",
    "02_supplied_world",
    "03_bag_initial",
    "04_filter_material",
    "05_compare_affix",
    "06_set_bonus",
    "07_locked_protection",
    "08_batch_salvage",
    "09_expanded",
    "10_enhanced",
    "11_after_tome",
    "12_split_mode",
    "13_sorted_merged",
    "14_discard_confirm",
    "15_city_panel_closed",
    "16_wilds_potion",
    "17_city_return",
    "18_final_panel",
]
RESUME_SHOTS = ["20_resumed_panel", "21_resumed_world"]
EXPECTED_EQUIPMENT = {
    "weapon": "starter",
    "armor": "kit.1",
    "helmet": "kit.2",
    "boots": "kit.3",
    "belt": "kit.4",
}
EXPECTED_STACKS = {
    "item.health_potion": 2,
    "item.greater_potion": 1,
    "item.ember_dust": 6,
    "item.moon_shard": 2,
}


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


def psql(container: str, sql: str) -> str:
    completed = subprocess.run(
        ["docker", "exec", container, "psql", "-XAt", "-U", "postgres", "-v", "ON_ERROR_STOP=1", "-c", sql],
        check=True, text=True, capture_output=True,
    )
    return completed.stdout.strip()


def psql_json(container: str, sql: str):
    raw = psql(container, sql)
    return json.loads(raw) if raw else None


def client_env(output: Path, label: str) -> dict:
    env = os.environ.copy()
    env.pop("DATABASE_URL", None)
    env["GODOT_SILENCE_ROOT_WARNING"] = "1"
    settings = output / "settings"
    settings.mkdir(parents=True, exist_ok=True)
    env["MINI_LEGEND_AUDIO_CONFIG"] = str(settings / f"{label}-audio.cfg")
    env["MINI_LEGEND_FEEDBACK_CONFIG"] = str(settings / f"{label}-feedback.cfg")
    env.setdefault("DISPLAY", os.environ.get("DISPLAY", ""))
    return env


class WsInspector:
    """Incrementally scans masked client WebSocket frames for a use action."""

    def __init__(self) -> None:
        self.buffer = bytearray()
        self.handshake_done = False
        self.is_world = False

    def feed(self, data: bytes) -> bool:
        self.buffer.extend(data)
        if not self.handshake_done:
            header_end = self.buffer.find(b"\r\n\r\n")
            if header_end < 0:
                return False
            self.is_world = b"/world" in bytes(self.buffer[:header_end])
            del self.buffer[:header_end + 4]
            self.handshake_done = True
        found = False
        while True:
            if len(self.buffer) < 2:
                break
            second = self.buffer[1]
            masked = bool(second & 0x80)
            length = second & 0x7F
            pos = 2
            if length == 126:
                if len(self.buffer) < 4:
                    break
                length = int.from_bytes(self.buffer[2:4], "big")
                pos = 4
            elif length == 127:
                if len(self.buffer) < 10:
                    break
                length = int.from_bytes(self.buffer[2:10], "big")
                pos = 10
            mask = b""
            if masked:
                if len(self.buffer) < pos + 4:
                    break
                mask = bytes(self.buffer[pos:pos + 4])
                pos += 4
            if len(self.buffer) < pos + length:
                break
            payload = bytes(self.buffer[pos:pos + length])
            if masked:
                payload = bytes(byte ^ mask[index % 4] for index, byte in enumerate(payload))
            if self.is_world and (b'"action":"use"' in payload or b'"action": "use"' in payload):
                found = True
            del self.buffer[:pos + length]
        return found


class ActionCutProxy:
    """Forwards an inventory use action upstream, drops its confirmation, then cuts once."""

    def __init__(self, upstream_port: int, hold_seconds: float = 0.45, resume_hold: float = 0.35):
        self.upstream_port = upstream_port
        self.hold_seconds = hold_seconds
        self.resume_hold = resume_hold
        self.server: asyncio.AbstractServer | None = None
        self.port = 0
        self.enabled = True
        self.writers: set = set()
        self.detected = False
        self.cut_done = False
        self.cut_at = 0.0
        self.resumed_at = 0.0
        self.forwarded_at = 0.0

    async def start(self) -> None:
        self.server = await asyncio.start_server(self._handle, "127.0.0.1", 0)
        self.port = self.server.sockets[0].getsockname()[1]

    async def _handle(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        upstream = None
        self.writers.add(writer)
        try:
            if not self.enabled:
                return
            upstream_reader, upstream = await asyncio.open_connection("127.0.0.1", self.upstream_port)
            self.writers.add(upstream)
            if not self.enabled:
                return
            state = {"hold_until": 0.0, "triggered": False}

            async def client_to_upstream() -> None:
                inspector = WsInspector()
                try:
                    while data := await reader.read(8192):
                        upstream.write(data)
                        await upstream.drain()
                        if not self.cut_done and not state["triggered"] and inspector.feed(data):
                            state["triggered"] = True
                            self.cut_done = True
                            self.detected = True
                            self.forwarded_at = time.monotonic()
                            state["hold_until"] = time.monotonic() + self.hold_seconds
                            asyncio.create_task(self._cut_once())
                except (OSError, ConnectionError, asyncio.CancelledError):
                    pass

            async def upstream_to_client() -> None:
                try:
                    while data := await upstream_reader.read(8192):
                        if time.monotonic() < float(state["hold_until"]):
                            continue
                        writer.write(data)
                        await writer.drain()
                except (OSError, ConnectionError, asyncio.CancelledError):
                    pass

            tasks = [asyncio.create_task(client_to_upstream()), asyncio.create_task(upstream_to_client())]
            try:
                done, pending = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
                for task in pending:
                    task.cancel()
                await asyncio.gather(*pending, return_exceptions=True)
            finally:
                for task in tasks:
                    if not task.done():
                        task.cancel()
        except (OSError, ConnectionError, asyncio.CancelledError):
            pass
        finally:
            for item in (writer, upstream):
                if item is not None:
                    self.writers.discard(item)
                    try:
                        item.transport.abort()
                    except Exception:
                        pass

    async def _cut_once(self) -> None:
        await asyncio.sleep(self.hold_seconds)
        self.cut_at = time.monotonic()
        self.enabled = False
        for writer in tuple(self.writers):
            try:
                writer.transport.abort()
            except Exception:
                pass
        await asyncio.sleep(self.resume_hold)
        self.enabled = True
        self.resumed_at = time.monotonic()

    async def close(self) -> None:
        self.enabled = False
        for writer in tuple(self.writers):
            try:
                writer.transport.abort()
            except Exception:
                pass
        if self.server is not None:
            self.server.close()
            await self.server.wait_closed()


async def run_retry_edge(args, server: ServerProcess, output: Path) -> dict:
    directory = output / "retry"
    if directory.exists():
        shutil.rmtree(directory)
    directory.mkdir(parents=True, exist_ok=True)
    (directory / "shots").mkdir(exist_ok=True)
    proxy = ActionCutProxy(server.port)
    await proxy.start()
    suffix = uuid.uuid4().hex[:6]
    try:
        extra = [
            f"--server-url=http://127.0.0.1:{proxy.port}",
            f"--username=retry_{suffix}", "--password=nightfall1", f"--character=重试{suffix[:4]}",
            f"--dir={directory}", f"--shots-dir={directory / 'shots'}", "--phase=retry",
        ]
        result = await run_godot(args, "client-retry", output, extra,
                                 "res://tests/inventory_smoke.gd", 140)
        retry = result.get("notes", {}).get("retry", {})
        require(proxy.detected, "retry: proxy never observed a use action frame")
        require(bool(retry.get("request_id")), f"retry: missing request id evidence: {retry}")
        require(retry.get("pending_while_offline") is True, "retry: inflight inventory op was lost across the cut")
        require(int(retry.get("generation_after", 0)) > int(retry.get("generation_before", 0)),
                "retry: client did not reconnect with a new generation")
        require(retry.get("duplicate_confirmation") is True, "retry: replay was not marked duplicate")
        require(int(retry.get("confirmations", 0)) == 1, "retry: expected exactly one replayed confirmation")
        require(int(retry.get("bag_size", 0)) == 14 and retry.get("tome_removed") is True,
                "retry: tome use duplicated or lost")
        require(int(retry.get("level", 0)) == 2 and int(retry.get("xp", 0)) == 60,
                "retry: tome experience applied twice or lost")
        evidence = {
            "result": "pass", "retry": retry,
            "proxy": {
                "detected": proxy.detected, "hold_seconds": proxy.hold_seconds,
                "resume_hold_seconds": proxy.resume_hold,
                "forward_to_cut_ms": round((proxy.cut_at - proxy.forwarded_at) * 1000),
                "cut_to_resume_ms": round((proxy.resumed_at - proxy.cut_at) * 1000),
            },
        }
        print(f"[inventory] retry edge PASS (req={retry.get('request_id', '')[:8]})", flush=True)
        return evidence
    finally:
        await proxy.close()


def prepare_fullbag_content(args, output: Path) -> Path:
    data = json.loads(Path(args.content).read_text(encoding="utf-8"))
    for map_id in ("map.embermoon_city", "map.embermoon_wilds"):
        data["growth"][map_id]["player"]["bag_capacity"] = 16
        data["growth"][map_id]["bag_expand"] = {"step": 20, "max_capacity": 16, "costs": []}
    wilds = data["growth"]["map.embermoon_wilds"]
    for rule in wilds.get("monsters", {}).values():
        rule["drops"] = [{"item": "item.ashcopper_ring", "weight": 100}]
    for rule in data["combat"]["map.embermoon_wilds"].get("monsters", {}).values():
        stats = rule.get("stats")
        if isinstance(stats, dict):
            stats["max_hp"] = 1
            stats["attack_damage"] = 1
    path = output / "fullbag" / "maps.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    return path


async def run_fullbag_edge(args, output: Path, database_url: str) -> dict:
    directory = output / "fullbag"
    if directory.exists():
        shutil.rmtree(directory)
    directory.mkdir(parents=True, exist_ok=True)
    (directory / "shots").mkdir(exist_ok=True)
    content = prepare_fullbag_content(args, output)
    server = ServerProcess(args, "server-fullbag", directory, database_url)
    server.content = str(content)
    await server.start()
    try:
        suffix = uuid.uuid4().hex[:6]
        extra = [
            f"--server-url=http://127.0.0.1:{server.port}",
            f"--username=fullbag_{suffix}", "--password=nightfall1", f"--character=满包{suffix[:4]}",
            f"--dir={directory}", f"--shots-dir={directory / 'shots'}", "--phase=fullbag",
        ]
        result = await run_godot(args, "client-fullbag", output, extra,
                                 "res://tests/inventory_smoke.gd", 180)
        fullbag = result.get("notes", {}).get("fullbag", {})
        require(int(fullbag.get("capacity", 0)) == 16 and int(fullbag.get("full_entries", 0)) == 16,
                f"fullbag: fixture capacity/full entries mismatch: {fullbag}")
        require(fullbag.get("denied_reason") == "bag_full" and fullbag.get("split_denied_reason") == "bag_full",
                f"fullbag: bag_full denials missing: {fullbag}")
        require(int(fullbag.get("recovered_entries", 0)) == 16,
                f"fullbag: cleanup did not restore capacity: {fullbag}")
        exit_code = await server.stop()
        require(exit_code == 0 and "world shutdown completed" in await server.logs(),
                "fullbag: server did not shut down cleanly")
        logs = await server.logs()
        require("panic:" not in logs and "fatal error:" not in logs, "fullbag: server log contains a panic")
        evidence = {"result": "pass", "fullbag": fullbag}
        print(f"[inventory] fullbag edge PASS (16/16 denied -> discard -> recovered)", flush=True)
        return evidence
    finally:
        if server.proc is not None and server.proc.returncode is None:
            await server.stop("SIGKILL")


class ServerProcess:
    def __init__(self, args, label: str, output: Path, database_url: str):
        self.args = args
        self.label = label
        self.output = output
        self.database_url = database_url
        self.port = 0
        self.start_count = 0
        self.log_paths: list[Path] = []
        self.proc: asyncio.subprocess.Process | None = None
        self.log_file = None
        self.content: str | None = None

    async def start(self) -> int:
        env = os.environ.copy()
        env["DATABASE_URL"] = self.database_url
        self.start_count += 1
        log_path = self.output / (
            f"{self.label}.log" if self.start_count == 1 else f"{self.label}-{self.start_count}.log"
        )
        self.log_paths.append(log_path)
        self.log_file = log_path.open("w", encoding="utf-8")
        self.proc = await asyncio.create_subprocess_exec(
            self.args.server,
            "-addr", f"127.0.0.1:{self.port}",
            "-content", self.content or self.args.content,
            "-map", "map.embermoon_city",
            "-maps", ",".join(MAP_IDS),
            "-instances", "1",
            "-realm-name", "余烬月城",
            stdout=self.log_file,
            stderr=asyncio.subprocess.STDOUT,
            env=env,
        )
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline:
            if self.proc.returncode is not None:
                raise ScenarioError(f"{self.label}: server exited early with {self.proc.returncode}")
            text = await read_text(log_path)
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


async def run_godot(args, label: str, output: Path, extra: list[str], script: str, timeout: float) -> dict:
    env = client_env(output, label)
    log_path = output / f"{label}.log"
    result_path = output / f"{label}.json"
    with log_path.open("w", encoding="utf-8") as log:
        proc = await asyncio.create_subprocess_exec(
            args.godot,
            "--audio-driver", "Dummy",
            "--max-fps", "60",
            "--resolution", "960x540",
            "--rendering-method", "gl_compatibility",
            "--path", args.project,
            "--script", script,
            "--",
            *extra,
            f"--result={result_path}",
            stdout=log, stderr=asyncio.subprocess.STDOUT, env=env,
        )
        try:
            code = await asyncio.wait_for(proc.wait(), timeout=timeout)
        except asyncio.TimeoutError:
            proc.kill()
            await proc.wait()
            raise ScenarioError(f"{label}: Godot timed out after {timeout}s\n{(await read_text(log_path))[-3000:]}")
    log_text = await read_text(log_path)
    require(code == 0, f"{label}: Godot exited {code}\n{log_text[-3000:]}")
    require(not ERROR_RE.search(log_text), f"{label}: Godot log contains errors\n{log_text[-3000:]}")
    require(result_path.is_file(), f"{label}: missing result receipt")
    result = json.loads(result_path.read_text(encoding="utf-8"))
    require(result.get("result") == "pass" and not result.get("errors"),
            f"{label}: result failed: {result.get('errors')}")
    return result


def stack_counts(entries: list) -> dict:
    counts: dict = {}
    for entry in entries:
        item_id = entry.get("item")
        stem = item_id.removeprefix("item.") if isinstance(item_id, str) else ""
        if stem in ("health_potion", "greater_potion", "ember_dust", "moon_shard", "night_tome"):
            counts[item_id] = counts.get(item_id, 0) + int(entry.get("count", 1))
    return counts


async def scenario(args, server: ServerProcess, container: str, output: Path) -> dict:
    shots_dir = output / "shots"
    low_shots_dir = output / "shots-low"
    initial_dir = output / "initial"
    resume_dir = output / "resume"
    low_dir = output / "low"
    for directory in [shots_dir, low_shots_dir, initial_dir, resume_dir, low_dir]:
        if directory.exists():
            shutil.rmtree(directory)
        directory.mkdir(parents=True, exist_ok=True)
    suffix = uuid.uuid4().hex[:6]
    base_url = f"http://127.0.0.1:{server.port}"
    username = f"inv_{suffix}"
    password = "nightfall1"
    character = f"行囊{suffix[:4]}"
    common_args = [
        f"--server-url={base_url}",
        f"--username={username}",
        f"--password={password}",
        f"--character={character}",
    ]
    initial_extra = common_args + [
        f"--dir={initial_dir}",
        f"--shots-dir={shots_dir}",
        "--phase=initial",
    ]
    t0 = time.monotonic()
    initial_result = await run_godot(args, "client-initial", output, initial_extra,
                                     "res://tests/inventory_smoke.gd", 340)
    initial_notes = initial_result.get("notes", {})
    for name in INITIAL_SHOTS:
        image = shots_dir / f"{name}.png"
        require(image.is_file() and image.stat().st_size > 4096, f"initial screenshot missing/tiny: {name}")
    supply = initial_notes.get("supply", {})
    require(supply.get("event", {}).get("reason") == "supplied" and len(supply.get("event", {}).get("items", [])) == 17,
            f"supply kit evidence mismatch: {supply}")
    require(int(supply.get("bag_size", 0)) == 15, f"supply bag size mismatch: {supply}")
    require(supply.get("stacked_counts") == {"item.health_potion": 3, "item.greater_potion": 1,
                                             "item.ember_dust": 2, "item.night_tome": 1},
            f"supply stack evidence mismatch: {supply.get('stacked_counts')}")
    require(len(supply.get("rare_bracer", {}).get("affixes", [])) == 1,
            f"rare bracer affix evidence missing: {supply.get('rare_bracer')}")
    initial = initial_notes.get("initial", {})
    equipment = initial.get("equipment", {})
    require(equipment == EXPECTED_EQUIPMENT, f"initial equipment mismatch: {equipment}")
    growth = initial.get("growth", {})
    require(growth.get("currencies") == {"gold": 8, "moon_essence": 2},
            f"initial currencies mismatch: {growth.get('currencies')}")
    require(int(growth.get("bag_capacity", 0)) == 220, f"expanded capacity missing: {growth.get('bag_capacity')}")
    require(int(growth.get("level", 0)) >= 2, f"tome xp did not level up: {growth.get('level')}")
    bag = initial.get("bag", [])
    require(len(bag) == 9, f"initial bag size mismatch: {len(bag)}")
    require(stack_counts(bag) == EXPECTED_STACKS, f"initial stack counts mismatch: {stack_counts(bag)}")
    armor_entry = next((entry for entry in bag if entry.get("id") == "kit.1"), {})
    require(int(armor_entry.get("enhance", 0)) == 1, f"enhanced armor missing: {armor_entry}")
    require(not any(entry.get("id") in ("kit.7", "kit.10") for entry in bag),
            "salvaged equipment still in bag")
    require(not any(entry.get("item") == "item.night_tome" for entry in bag), "used tome still in bag")
    audio = initial.get("audio", {})
    require(all(bool(audio.get(key)) for key in ("enhance", "salvage", "use", "split", "lock")),
            f"inventory audio cues missing: {audio}")
    require(int(initial.get("world_gear_count", 0)) >= 4,
            f"world gear meshes missing after set equip: {initial.get('world_gear_count')}")
    potion = initial.get("wilds_potion", {})
    require(int(potion.get("event", {}).get("amount", 0)) > 0,
            f"wilds potion use evidence mismatch: {potion}")
    require(int(potion.get("stack_before", 0)) == 3 and int(potion.get("stack_after", 0)) == 2,
            f"potion stack evidence mismatch: {potion}")
    require(len(initial.get("set_equips", [])) == 4, "set equip evidence missing")
    frames = initial.get("world_frames", {})
    require(int(frames.get("count", 0)) > 0 and int(frames.get("peak_draw_calls", 0)) > 0,
            f"world frame metrics missing: {frames}")
    renderer = initial_result.get("renderer", {})
    require(renderer.get("method") == "gl_compatibility", f"unexpected renderer: {renderer}")
    print(f"[inventory] initial run PASS ({time.monotonic() - t0:.1f}s, "
          f"p95 {frames.get('p95_ms')}ms, peak {frames.get('peak_draw_calls')} draw calls)", flush=True)

    # Graceful shutdown persists progress; inspect PostgreSQL JSONB.
    exit_code = await server.stop()
    require(exit_code == 0 and "world shutdown completed" in await server.logs(),
            "server did not shut down cleanly after initial run")
    row = psql_json(container, (
        "SELECT json_build_object('character_id', character_id, 'map_id', map_id, "
        "'progress', progress_state)::text FROM characters "
        f"WHERE name='{character}' LIMIT 1"
    ))
    require(row is not None, "character row missing after shutdown")
    progress = row["progress"]
    require(progress.get("equipment") == EXPECTED_EQUIPMENT,
            f"persisted equipment mismatch: {progress.get('equipment')}")
    require(progress.get("equipped") == "starter", f"persisted equipped weapon mismatch: {progress.get('equipped')}")
    require(progress.get("supply_kit_granted") is True, "supply_kit_granted not persisted")
    require(progress.get("currencies") == {"gold": 8, "moon_essence": 2},
            f"persisted currencies mismatch: {progress.get('currencies')}")
    require(int(progress.get("bag_capacity", 0)) == 220,
            f"persisted bag capacity mismatch: {progress.get('bag_capacity')}")
    persisted_bag = progress.get("bag", [])
    require(len(persisted_bag) == 9, f"persisted bag size mismatch: {len(persisted_bag)}")
    require(stack_counts(persisted_bag) == EXPECTED_STACKS,
            f"persisted stack counts mismatch: {stack_counts(persisted_bag)}")
    persisted_ids = [entry.get("id") for entry in persisted_bag]
    require(set(persisted_ids[:5]) == {"starter", "kit.1", "kit.2", "kit.3", "kit.4"},
            f"persisted equipment ordering mismatch: {persisted_ids}")
    require(all(not str(entry.get("item", "")).startswith("item.kit") for entry in persisted_bag[5:]),
            f"non-equipment entries not grouped after equipment: {persisted_ids}")
    require(all(not entry.get("locked", False) for entry in persisted_bag),
            "persisted bag left an item locked after unlock")
    persisted_armor = next((entry for entry in persisted_bag if entry.get("id") == "kit.1"), {})
    require(int(persisted_armor.get("enhance", 0)) == 1, f"persisted enhance mismatch: {persisted_armor}")
    require(all(int(entry.get("count", 0) or 0) <= 1 for entry in persisted_bag[:5]),
            "equipment entries must not carry stack counts")
    require(not any(entry.get("item") == "item.night_tome" for entry in persisted_bag),
            "used tome persisted")
    require(not any(entry.get("id") in ("kit.7", "kit.10") or entry.get("item") == "item.emberforged_medal"
                    for entry in persisted_bag), "salvaged item persisted")
    ops = progress.get("inventory_ops", [])
    require(1 <= len(ops) <= 32, f"persisted ops log size out of range: {len(ops)}")
    op_kinds = {entry.get("op") for entry in ops}
    require({"use", "split", "salvage", "expand", "enhance"} <= op_kinds,
            f"persisted ops log missing inventory kinds: {op_kinds}")
    require(len({entry.get("request_id") for entry in ops}) == len(ops),
            "persisted ops log repeats request ids")
    require(all(entry.get("payload") for entry in ops), "persisted ops log has empty payloads")
    require(all(int(entry.get("count", 0) or 0) == 0 for entry in persisted_bag[:5]),
            "persisted equipment entries should omit stack count values")
    require(row["map_id"] == "map.embermoon_city", f"persisted map mismatch: {row['map_id']}")
    print("[inventory] PostgreSQL persistence PASS", flush=True)

    restarted_port = await server.start()
    require(restarted_port == server.port, "restarted server moved ports")
    await asyncio.sleep(0.2)
    common_args[0] = f"--server-url=http://127.0.0.1:{server.port}"
    resume_extra = common_args + [
        f"--dir={resume_dir}",
        f"--shots-dir={shots_dir}",
        "--phase=resume",
    ]
    t1 = time.monotonic()
    resume_result = await run_godot(args, "client-resume", output, resume_extra,
                                    "res://tests/inventory_smoke.gd", 200)
    for name in RESUME_SHOTS:
        image = shots_dir / f"{name}.png"
        require(image.is_file() and image.stat().st_size > 4096, f"resume screenshot missing/tiny: {name}")
    resume_notes = resume_result.get("notes", {})
    resume = resume_notes.get("resume", {})
    require(resume.get("equipment") == EXPECTED_EQUIPMENT, f"resumed equipment mismatch: {resume.get('equipment')}")
    require(len(resume.get("bag", [])) == 9, "resumed bag size mismatch")
    resume_growth = resume.get("growth", {})
    require(resume_growth.get("currencies") == {"gold": 8, "moon_essence": 2},
            f"resumed currencies mismatch: {resume_growth.get('currencies')}")
    require(int(resume_growth.get("bag_capacity", 0)) == 220, "resumed capacity mismatch")
    require(int(resume_growth.get("level", 0)) >= 2, "resumed level mismatch")
    require(stack_counts(resume.get("bag", [])) == EXPECTED_STACKS, "resumed stack counts mismatch")
    require(int(next((e for e in resume.get("bag", []) if e.get("id") == "kit.1"), {}).get("enhance", 0)) == 1,
            "resumed enhance missing")
    require(int(resume.get("world_gear_count", 0)) >= 4, "resumed world gear mesh count low")
    print(f"[inventory] resume persistence PASS ({time.monotonic() - t1:.1f}s)", flush=True)

    low_extra = common_args + [
        f"--dir={low_dir}",
        f"--shots-dir={low_shots_dir}",
        "--phase=resume",
        "--quality=low",
    ]
    low_result = await run_godot(args, "client-low", output, low_extra,
                                 "res://tests/inventory_smoke.gd", 200)
    for name in RESUME_SHOTS:
        image = low_shots_dir / f"{name}.png"
        require(image.is_file() and image.stat().st_size > 4096, f"low-quality screenshot missing/tiny: {name}")
    low_resume = low_result.get("notes", {}).get("resume", {})
    require(low_resume.get("equipment") == EXPECTED_EQUIPMENT, "low-quality resumed equipment mismatch")
    require(int(low_resume.get("growth", {}).get("bag_capacity", 0)) == 220, "low-quality capacity mismatch")
    print("[inventory] low-quality pass PASS", flush=True)

    retry_evidence = await run_retry_edge(args, server, output)
    logs = await server.logs()
    require("panic:" not in logs and "fatal error:" not in logs, "server log contains a panic")
    exit_code = await server.stop()
    require(exit_code == 0 and "world shutdown completed" in await server.logs(),
            "server did not shut down cleanly")
    fullbag_evidence = await run_fullbag_edge(args, output, server.database_url)
    summary = {
        "result": "pass",
        "shots": {
            "standard": [str(shots_dir / f"{name}.png") for name in INITIAL_SHOTS + RESUME_SHOTS],
            "low": [str(low_shots_dir / f"{name}.png") for name in RESUME_SHOTS],
        },
        "initial": {
            "supply": supply,
            "growth": growth,
            "equipment": equipment,
            "bag": bag,
            "audio": audio,
            "wilds_potion": potion,
            "world_frames": frames,
            "draw_calls_by_shot": initial_notes.get("draw_calls_by_shot"),
            "renderer": renderer,
        },
        "resume": {
            "growth": resume_growth,
            "equipment": resume.get("equipment"),
            "bag": resume.get("bag"),
            "world_gear_count": resume.get("world_gear_count"),
            "frames": resume.get("frames"),
            "renderer": resume_result.get("renderer"),
        },
        "low": {
            "equipment": low_resume.get("equipment"),
            "growth": low_resume.get("growth"),
            "frames": low_resume.get("frames"),
            "renderer": low_result.get("renderer"),
        },
        "retry": retry_evidence,
        "fullbag": fullbag_evidence,
        "persisted": {
            "character_id": row["character_id"],
            "map_id": row["map_id"],
            "equipment": progress.get("equipment"),
            "bag_ids": persisted_ids,
            "bag": persisted_bag,
            "currencies": progress.get("currencies"),
            "bag_capacity": progress.get("bag_capacity"),
            "bag_next": progress.get("bag_next"),
            "ops_count": len(ops),
            "op_kinds": sorted(kind for kind in op_kinds if kind),
            "supply_kit_granted": progress.get("supply_kit_granted"),
        },
        "environment": {
            "timestamp_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
            "godot": args.godot_version,
            "server": args.server,
            "content": args.content,
            "python": platform.python_version(),
            "platform": platform.platform(),
            "kernel": platform.release(),
            "cpu_count": os.cpu_count(),
            "display": os.environ.get("DISPLAY", ""),
            "renderer": "Godot gl_compatibility under Xvfb (Mesa llvmpipe software rasterizer)",
        },
    }
    (output / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return summary


async def run(args, output: Path, container: str, database_url: str) -> dict:
    server = ServerProcess(args, "server", output, database_url)
    started = time.monotonic()
    try:
        await server.start()
        summary = await scenario(args, server, container, output)
        report = {"result": "pass", "summary": summary,
                  "seconds": round(time.monotonic() - started, 2),
                  "environment": summary["environment"]}
        (output / "result.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        return report
    finally:
        if server.proc is not None:
            await server.stop("SIGKILL")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--project", required=True)
    parser.add_argument("--server", required=True)
    parser.add_argument("--content", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.godot = shutil.which(args.godot) or args.godot
    args.content = str(Path(args.content).resolve())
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
        container_ip = docker(
            "inspect", "--format", "{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}",
            container, capture=True,
        ).stdout.strip()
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
        print(f"PASS inventory check: {args.output / 'result.json'} ({report['seconds']}s)")
        return report
    except (OSError, RuntimeError, ScenarioError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        print(f"FAIL inventory check: {error}", file=sys.stderr)
        sys.exit(1)
    finally:
        if container is not None:
            subprocess.run(["docker", "stop", "--time", "2", container],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


if __name__ == "__main__":
    main()
