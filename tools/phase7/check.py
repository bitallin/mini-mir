"""Run the Phase 7 map expansion, portal, boss and duel checks against real Go,
PostgreSQL and Godot.

Scenarios:
* journey  one Godot client registers/creates/enters through RealmEntry, proves
           the level gate at the Ashroad portal, completes the Phase 6 quest and
           auto-hunts to level 2, attempts a portal transfer while a PostgreSQL
           row lock blocks its checkpoint and the harness SIGKILLs the server
           (recovering on the source map), travels to the Sanctum through the
           normal ticket flow, restarts the server to prove destination map
           persistence, returns through the bidirectional portal, re-enters and
           walks to the Crown Lord arena for the boss presentation and frame
           metrics. PostgreSQL rows, schema v7, transfer audits and seven Xvfb
           screenshots are checked as evidence.
* arena    two real account/character tickets enter the Sanctum through the
           normal account API, settle a duel to death and a duel by forfeit,
           then fight the Crown Lord together (cooperative XP, enrage and one
           contested epic drop claimed atomically) and verify PostgreSQL audit
           rows, persisted progress, server metrics and clean shutdown.

Every scenario writes logs, JSON receipts, metrics and screenshots under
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
from datetime import datetime, timezone
from pathlib import Path

ERROR_RE = re.compile(r"SCRIPT ERROR|^ERROR:|^Parse Error:", re.MULTILINE)
PORT_RE = re.compile(r"listening on 127\.0\.0\.1:(\d+)")
REQUIRED_SHOTS = [
    "01_portal_level_gate",
    "02_portal_ready_level2",
    "03_interrupted_recovery",
    "04_sanctum_arrival",
    "05_sanctum_restored",
    "06_return_ashroad",
    "07_sanctum_boss",
]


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


async def wait_file(path: Path, description: str, timeout: float = 30.0, client=None) -> dict:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if client is not None and client.proc is not None and client.proc.returncode is not None:
            log = await read_text(client.log_path)
            raise ScenarioError(
                f"{client.label}: exited early ({client.proc.returncode}) while waiting for {description}\n{log[-2500:]}"
            )
        if path.is_file():
            try:
                return json.loads(path.read_text(encoding="utf-8"))
            except json.JSONDecodeError:
                pass
        await asyncio.sleep(0.03)
    if client is not None:
        log = await read_text(client.log_path)
        raise ScenarioError(f"timed out waiting for {description} ({path.name})\n{log[-2500:]}")
    raise ScenarioError(f"timed out waiting for {description} ({path.name})")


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
    def __init__(self, args, label: str, output: Path, database_url: str, instances: int = 1):
        self.args = args
        self.label = label
        self.output = output
        self.database_url = database_url
        self.instances = instances
        self.port = 0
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
            self.args.server,
            "-addr", f"127.0.0.1:{self.port}",
            "-content", self.args.content,
            "-map", "map.nightfall_ashroad",
            "-maps", "map.nightfall_ashroad,map.crown_sanctum",
            "-instances", str(self.instances),
            "-realm-name", "夜色边境",
            stdout=self.log_file,
            stderr=asyncio.subprocess.STDOUT,
            env=env,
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
    def __init__(self, args, label: str, output: Path, extra: list[str], script: str):
        self.args = args
        self.label = label
        self.output = output
        self.extra = extra
        self.script = script
        self.env = client_env(output, label)
        self.env.setdefault("DISPLAY", os.environ.get("DISPLAY", ""))
        self.log_path = output / f"{label}.log"
        self.proc: asyncio.subprocess.Process | None = None

    async def start(self) -> None:
        with self.log_path.open("w", encoding="utf-8") as log:
            self.proc = await asyncio.create_subprocess_exec(
                self.args.godot,
                "--audio-driver", "Dummy",
                "--max-fps", "60",
                "--resolution", "960x540",
                "--rendering-method", "gl_compatibility",
                "--path", self.args.project,
                "--script", self.script,
                "--",
                *self.extra,
                stdout=log, stderr=asyncio.subprocess.STDOUT, env=self.env,
            )

    async def wait(self, timeout: float = 60.0) -> dict:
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
            raise ScenarioError(f"{self.label}: client failed ({code})\n{log[-3000:]}")
        return {"exit_code": code, "log": self.log_path.name}

    async def terminate(self) -> None:
        if self.proc is not None and self.proc.returncode is None:
            self.proc.terminate()
            try:
                await asyncio.wait_for(self.proc.wait(), timeout=5)
            except asyncio.TimeoutError:
                self.proc.kill()
                await self.proc.wait()


def psql(container: str, sql: str) -> str:
    completed = subprocess.run(
        ["docker", "exec", container, "psql", "-XAt", "-U", "postgres", "-v", "ON_ERROR_STOP=1", "-c", sql],
        check=True, text=True, capture_output=True,
    )
    return completed.stdout.strip()


async def start_row_lock(container: str, character_id: str, sleep_s: int = 4) -> asyncio.subprocess.Process:
    sql = (
        "BEGIN; SELECT 1 FROM characters WHERE character_id = '%s' FOR UPDATE; "
        "SELECT pg_sleep(%d); COMMIT;" % (character_id, sleep_s)
    )
    proc = await asyncio.create_subprocess_exec(
        "docker", "exec", container, "psql", "-XAt", "-U", "postgres", "-v", "ON_ERROR_STOP=1", "-c", sql,
        stdout=asyncio.subprocess.DEVNULL, stderr=asyncio.subprocess.DEVNULL,
    )
    deadline = time.monotonic() + 5.0
    while time.monotonic() < deadline:
        active = int(psql(container, (
            "SELECT count(*) FROM pg_stat_activity WHERE state='active' "
            "AND query LIKE '%pg_sleep%' AND query LIKE '%FOR UPDATE%'"
        )) or "0")
        if active >= 1:
            await asyncio.sleep(0.25)
            return proc
        await asyncio.sleep(0.05)
    proc.terminate()
    raise ScenarioError("PostgreSQL row-lock helper did not become active")


async def wait_lock_wait(container: str, timeout: float = 6.0) -> bool:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        waiting = int(psql(container, (
            "SELECT count(*) FROM pg_stat_activity WHERE state='active' AND wait_event_type='Lock' "
            "AND query LIKE '%SELECT revision, map_id FROM characters%'"
        )) or "0")
        if waiting >= 1:
            return True
        await asyncio.sleep(0.05)
    return False


async def scenario_journey(args, output: Path, database_url: str, container: str) -> dict:
    require(bool(os.environ.get("DISPLAY")), "journey scenario requires DISPLAY (run under xvfb-run)")
    journey_dir = output / "journey"
    shots_dir = journey_dir / "shots"
    if journey_dir.exists():
        shutil.rmtree(journey_dir)
    shots_dir.mkdir(parents=True, exist_ok=True)
    server = ServerProcess(args, "journey-server", journey_dir, database_url, instances=1)
    client = None
    lock_proc = None
    try:
        port = await server.start()
        suffix = f"{time.time_ns() % 1000000:06d}"
        username = f"journey_{suffix}"
        password = "nightfall1"
        character = "烬行旅者"
        server_url = f"http://127.0.0.1:{port}"
        extra = [
            f"--server-url={server_url}",
            f"--username={username}",
            f"--password={password}",
            f"--character={character}",
            f"--dir={journey_dir}",
            f"--shots-dir={shots_dir}",
            f"--result={journey_dir / 'result.json'}",
        ]
        client = ClientProcess(args, "client-journey", journey_dir, extra, "res://tests/phase7_smoke.gd")
        await client.start()
        ready = await wait_file(journey_dir / "portal_ready.json", "portal_ready receipt", 120.0, client)
        character_id = str(ready.get("self_id", ""))
        require(re.fullmatch(r"[0-9a-fA-F-]{36}", character_id) is not None, "invalid character id")
        require(ready.get("map_id") == "map.nightfall_ashroad", f"portal ready map mismatch: {ready.get('map_id')}")
        require(int(ready.get("growth", {}).get("level", 0)) >= 2, "character did not reach level 2")
        require(ready.get("quest", {}).get("status") == "completed", "quest was not completed before portal")
        require(ready.get("checkpoint_settled") is True, "portal checkpoint was not settled before lock")
        require(ready.get("portal_view", {}).get("id") == "portal.ashroad_sanctum",
                f"Ashroad portal view missing: {ready.get('portal_view')}")

        # Interrupted transfer: block the transfer checkpoint on the character
        # row, send the portal action, wait until the server checkpoint is
        # provably waiting on the lock, then SIGKILL the server.
        lock_proc = await start_row_lock(container, character_id, 4)
        (journey_dir / "run-transfer-attempt").write_text("go\n", encoding="utf-8")
        await wait_file(journey_dir / "transfer_attempt_sent.json", "transfer attempt receipt", 15.0, client)
        blocked = await wait_lock_wait(container, 6.0)
        require(blocked, "portal transfer checkpoint never blocked on the PostgreSQL row lock")
        await server.stop("SIGKILL")
        try:
            await asyncio.wait_for(lock_proc.wait(), timeout=8)
        except asyncio.TimeoutError:
            lock_proc.terminate()
            await lock_proc.wait()
        lock_proc = None
        persisted_map = psql(container, f"SELECT map_id FROM characters WHERE character_id='{character_id}'")
        require(persisted_map == "map.nightfall_ashroad",
                f"interrupted transfer committed map change: {persisted_map!r}")
        transfer_audits = int(psql(
            container,
            f"SELECT count(*) FROM settlement_audit WHERE subject_id='{character_id}' AND kind='transfer'",
        ) or "0")
        require(transfer_audits == 0, "interrupted transfer wrote a settlement audit before commit")
        await asyncio.sleep(0.15)
        restarted_port = await server.start()
        require(restarted_port == port, "restarted server moved ports")

        interrupted = await wait_file(journey_dir / "interrupted_recovered.json", "interrupted recovery receipt", 40.0, client)
        require(interrupted.get("map_id") == "map.nightfall_ashroad",
                f"interrupted transfer recovered on wrong map: {interrupted.get('map_id')}")
        require(interrupted.get("old_instance") != interrupted.get("instance_id"), "reconnect did not create a new instance")
        require(int(interrupted.get("recovery_ms", 0)) > 0, "interrupted recovery timing missing")
        require(int(interrupted.get("growth", {}).get("level", 0)) >= 2, "level lost in interrupted recovery")

        arrival = await wait_file(journey_dir / "sanctum_arrival.json", "sanctum arrival receipt", 30.0, client)
        require(arrival.get("map_id") == "map.crown_sanctum", f"arrival map mismatch: {arrival.get('map_id')}")
        require(arrival.get("hud", {}).get("map_name") == "烬冠圣所", f"HUD map label mismatch: {arrival.get('hud')}")
        require(arrival.get("hud", {}).get("main_style_id") == "scene.crown_sanctum",
                "sanctum map style was not loaded")
        require(arrival.get("hud", {}).get("has_minimap") is True, "sanctum minimap missing")
        require(arrival.get("quest", {}).get("status") == "completed", "quest state was not carried to sanctum")
        require(arrival.get("hud", {}).get("quest_state", {}).get("status") == "completed",
                "HUD quest tracker did not carry completed state")
        require(arrival.get("portal_view", {}).get("name") == "灰烬古道", "return portal label mismatch")

        pre_restart = await wait_file(journey_dir / "map2_before_restart.json", "sanctum pre-restart receipt", 30.0, client)
        require(pre_restart.get("map_id") == "map.crown_sanctum", "pre-restart map mismatch")
        require(pre_restart.get("checkpoint_settled") is True, "sanctum checkpoint did not settle before restart")
        db_map = psql(container, f"SELECT map_id FROM characters WHERE character_id='{character_id}'")
        require(db_map == "map.crown_sanctum", f"persisted map after transfer mismatch: {db_map!r}")
        cp_map = psql(container, (
            f"SELECT map_id FROM position_checkpoints WHERE character_id='{character_id}' "
            "ORDER BY committed_revision DESC LIMIT 1"
        ))
        require(cp_map == "map.crown_sanctum", f"persisted checkpoint map mismatch: {cp_map!r}")
        transfer_rows = psql(container, (
            f"SELECT count(*) FROM settlement_audit WHERE subject_id='{character_id}' AND kind='transfer'"
        ))
        require(int(transfer_rows) >= 1, "transfer settlement audit missing after commit")

        await server.stop("SIGKILL")
        await asyncio.sleep(0.15)
        restarted_again = await server.start()
        require(restarted_again == port, "second restarted server moved ports")
        restored = await wait_file(journey_dir / "map2_restored.json", "sanctum restored receipt", 40.0, client)
        require(restored.get("map_id") == "map.crown_sanctum", f"post-transfer restart map mismatch: {restored.get('map_id')}")
        require(restored.get("quest", {}).get("status") == "completed", "post-transfer restart lost quest state")
        require(int(restored.get("recovery_ms", 0)) > 0, "post-transfer recovery timing missing")
        growth_before = pre_restart.get("growth", {})
        growth_after = restored.get("growth", {})
        for key in ("level", "xp", "xp_next", "attack", "equipped"):
            require(growth_after.get(key) == growth_before.get(key),
                    f"growth field {key} changed across sanctum restart")

        returned = await wait_file(journey_dir / "returned_ashroad.json", "return transfer receipt", 30.0, client)
        require(returned.get("map_id") == "map.nightfall_ashroad", f"return map mismatch: {returned.get('map_id')}")
        require(returned.get("hud", {}).get("map_name") == "灰烬古道", "return HUD map label mismatch")
        require(returned.get("hud", {}).get("main_style_id") == "scene.nightfall_ashroad",
                "Ashroad style did not restore after return")
        require(returned.get("portal_view", {}).get("name") == "烬冠圣所", "Ashroad portal label mismatch after return")

        boss = await wait_file(journey_dir / "boss_arena.json", "boss arena receipt", 45.0, client)
        boss_view = boss.get("boss_view", {})
        require(boss.get("map_id") == "map.crown_sanctum", "boss receipt map mismatch")
        require(boss_view.get("name") == "烬冠领主" and int(boss_view.get("max_hp", 0)) == 2400,
                f"boss presentation mismatch: {boss_view}")
        outcome = await client.wait(40.0)
        result = json.loads((journey_dir / "result.json").read_text(encoding="utf-8"))
        require(result.get("result") == "pass" and not result.get("errors"),
                f"journey client failed: {result.get('errors')}")
        notes = result.get("notes", {})
        frame_time = notes.get("frame_time", {})
        require(int(frame_time.get("count", 0)) > 0, "journey frame-time samples missing")
        require(int(frame_time.get("peak_draw_calls", 0)) > 0, "journey draw-call sample missing")
        shots = notes.get("shots", [])
        for name in REQUIRED_SHOTS:
            require(name in shots, f"client did not record screenshot {name}")
            image = shots_dir / f"{name}.png"
            require(image.is_file() and image.stat().st_size > 4096, f"missing or tiny screenshot {name}")
        for image in shots_dir.glob("*.png"):
            require(image.stem in REQUIRED_SHOTS, f"unexpected screenshot {image.name}")

        schema_version = int(psql(container, "SELECT max(version) FROM schema_migrations"))
        require(schema_version >= 7, f"schema version is {schema_version}, expected >= 7")
        transfer_rows = int(psql(
            container,
            f"SELECT count(*) FROM settlement_audit WHERE subject_id='{character_id}' AND kind='transfer'",
        ))
        require(transfer_rows >= 3, f"expected at least three committed transfers, got {transfer_rows}")
        portals = psql(container,
                       f"SELECT string_agg(DISTINCT detail->>'portal', ',') FROM settlement_audit "
                       f"WHERE subject_id='{character_id}' AND kind='transfer'")
        require("portal.ashroad_sanctum" in portals and "portal.sanctum_ashroad" in portals,
                f"transfer audits did not record both portals: {portals}")
        final_map = psql(container, f"SELECT map_id FROM characters WHERE character_id='{character_id}'")
        require(final_map == "map.crown_sanctum", f"final persisted map mismatch: {final_map!r}")
        cp_maps = psql(container, (
            f"SELECT string_agg(DISTINCT map_id, ',') FROM position_checkpoints WHERE character_id='{character_id}'"
        ))
        require("map.nightfall_ashroad" in cp_maps and "map.crown_sanctum" in cp_maps,
                f"checkpoint rows did not span both maps: {cp_maps}")
        quest_row = psql(container, (
            f"SELECT coalesce(quest_state->'quests'->'quest.ashroad_vigil'->>'status','') "
            f"FROM characters WHERE character_id='{character_id}'"
        ))
        require(quest_row == "completed", f"persisted quest state mismatch across maps: {quest_row!r}")
        logs = await server.logs()
        require("panic:" not in logs and "fatal error:" not in logs, "server log contains a panic")
        exit_code = await server.stop()
        require(exit_code == 0 and "world shutdown completed" in await server.logs(),
                "server did not shut down cleanly after journey scenario")
        log = await read_text(client.log_path)
        require(not ERROR_RE.search(log), "journey client log contains Godot errors")
        summary = {
            "result": "pass",
            "account": username,
            "character": character,
            "character_id": character_id,
            "restarted_port": restarted_port,
            "shots": sorted(REQUIRED_SHOTS),
            "screenshots": {
                name: {
                    "bytes": (shots_dir / f"{name}.png").stat().st_size,
                    "draw_calls": notes.get("draw_calls_by_shot", {}).get(name, {}),
                }
                for name in REQUIRED_SHOTS
            },
            "level_two": notes.get("level_two", {}),
            "interrupted": notes.get("interrupted", {}),
            "arrival": notes.get("arrival", {}),
            "sanctum_restored": notes.get("sanctum_restored", {}),
            "returned": notes.get("returned", {}),
            "boss": boss,
            "frame_time": frame_time,
            "persisted": {
                "schema_version": schema_version,
                "transfer_audits": transfer_rows,
                "portals": portals,
                "checkpoint_maps": cp_maps,
                "final_map": final_map,
                "quest_status": quest_row,
            },
            "renderer": result.get("renderer", {}),
            "client": outcome,
        }
        (journey_dir / "summary.json").write_text(
            json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )
        return summary
    finally:
        if lock_proc is not None and lock_proc.returncode is None:
            lock_proc.terminate()
            try:
                await asyncio.wait_for(lock_proc.wait(), timeout=2)
            except asyncio.TimeoutError:
                lock_proc.kill()
                await lock_proc.wait()
        if client is not None:
            await client.terminate()
        await server.stop()


async def scenario_arena(args, output: Path, database_url: str, container: str) -> dict:
    arena_dir = output / "arena"
    if arena_dir.exists():
        shutil.rmtree(arena_dir)
    arena_dir.mkdir(parents=True, exist_ok=True)
    server = ServerProcess(args, "arena-server", arena_dir, database_url, instances=1)
    result_path = arena_dir / "probe.json"
    probe_log = arena_dir / "probe.log"
    try:
        port = await server.start()
        with probe_log.open("w", encoding="utf-8") as log:
            process = await asyncio.create_subprocess_exec(
                args.probe,
                "--url", f"http://127.0.0.1:{port}",
                "--content", args.content,
                "--database-url", database_url,
                "--output", str(result_path),
                stdout=log, stderr=asyncio.subprocess.STDOUT,
            )
            try:
                exit_code = await asyncio.wait_for(process.wait(), timeout=120)
            except asyncio.TimeoutError:
                process.kill()
                await process.wait()
                raise ScenarioError(f"arena probe timed out\n{await read_text(probe_log)}")
        log_text = await read_text(probe_log)
        require(exit_code == 0, f"arena probe failed ({exit_code})\n{log_text[-3000:]}")
        require(not ERROR_RE.search(log_text), "arena probe log contains errors")
        receipt = json.loads(result_path.read_text(encoding="utf-8"))
        require(receipt.get("result") == "pass", "arena probe did not report pass")
        players = receipt.get("players", [])
        require(len(players) == 2, f"arena receipt needs two players: {players}")
        for player in players:
            require(re.fullmatch(r"[0-9a-fA-F-]{36}", str(player.get("character_id", ""))) is not None,
                    "arena receipt has an invalid character id")
            require(int(player.get("level", 0)) >= 6, f"arena fixture level missing: {player}")
        id_a, id_b = players[0]["character_id"], players[1]["character_id"]
        require(id_a != id_b, "arena players must have distinct characters")
        boss = receipt.get("boss", {})
        require(boss.get("monster_id") == "actor.sanctum_crown_lord.0",
                f"arena boss id mismatch: {boss.get('monster_id')}")
        require(boss.get("monster") == "monster.crown_lord" and int(boss.get("max_hp", 0)) == 2400,
                f"arena boss stats mismatch: {boss}")
        require(boss.get("enrage", {}).get("seen") is True and int(boss.get("enrage", {}).get("count", 0)) == 1,
                f"boss enrage event missing: {boss.get('enrage')}")
        require(boss.get("death", {}).get("seen") is True and boss.get("death", {}).get("killer") in (id_a, id_b),
                f"boss death event missing: {boss.get('death')}")
        drop = boss.get("epic_drop", {})
        require(drop.get("item") == "item.crown_moonspine" and drop.get("owner", "missing") == "",
                f"contested epic drop mismatch: {drop}")
        winner, loser = boss.get("pickup_winner"), boss.get("pickup_loser")
        require(winner in (id_a, id_b) and loser in (id_a, id_b) and winner != loser,
                f"contested pickup sides mismatch: winner={winner} loser={loser}")
        require(boss.get("pickup_denied") == "drop_gone", f"pickup denial mismatch: {boss}")
        for player in players:
            pieces = player.get("bag_items", [])
            if player["character_id"] == winner:
                require("item.crown_moonspine" in pieces, "contested epic pickup did not enter winner bag")
            else:
                require("item.crown_moonspine" not in pieces, "losing player received the contested epic drop")
        duels = receipt.get("duels", [])
        require(len(duels) == 2, f"expected two duel receipts: {duels}")
        by_outcome = {item.get("outcome"): item for item in duels}
        require(by_outcome.get("death", {}).get("winner") == id_a and by_outcome.get("death", {}).get("loser") == id_b,
                f"duel death receipt mismatch: {duels}")
        require(by_outcome.get("forfeit", {}).get("winner") == id_b and by_outcome.get("forfeit", {}).get("loser") == id_a,
                f"duel forfeit receipt mismatch: {duels}")

        schema_version = int(psql(container, "SELECT max(version) FROM schema_migrations"))
        require(schema_version >= 7, f"schema version is {schema_version}, expected >= 7")
        boss_audit = psql(container, (
            f"SELECT count(*) FROM settlement_audit WHERE kind='boss_kill' "
            f"AND subject_id='actor.sanctum_crown_lord.0' AND target_id='{boss.get('death', {}).get('killer')}' "
            f"AND drop_id='{drop.get('drop_id')}' AND item_id='item.crown_moonspine'"
        ))
        require(int(boss_audit) == 1, f"boss_kill settlement audit missing: {boss_audit}")
        contributors = psql(container, (
            f"SELECT coalesce(detail->'contributors'->>'{id_a}','0') || ',' || "
            f"coalesce(detail->'contributors'->>'{id_b}','0') FROM settlement_audit "
            f"WHERE kind='boss_kill' AND drop_id='{drop.get('drop_id')}'"
        ))
        parts = contributors.split(",")
        require(len(parts) == 2 and all(int(value) > 0 for value in parts),
                f"boss contributors missing: {contributors}")
        duel_rows = psql(container, (
            "SELECT coalesce(string_agg(detail->>'outcome' || ':' || winner_id || ':' || loser_id, ';' "
            "ORDER BY created_at, settlement_id), '') FROM settlement_audit WHERE kind='duel'"
        ))
        rows = sorted(filter(None, duel_rows.split(";")))
        expected_rows = sorted([f"death:{id_a}:{id_b}", f"forfeit:{id_b}:{id_a}"])
        require(rows == expected_rows, f"duel settlement audits mismatch: {duel_rows}")
        audit_maps = psql(container, (
            "SELECT string_agg(DISTINCT map_id, ',') FROM settlement_audit WHERE kind IN ('boss_kill','duel')"
        ))
        require(audit_maps == "map.crown_sanctum", f"settlement audit map mismatch: {audit_maps!r}")
        persisted = {}
        for player in players:
            character_id = player["character_id"]
            row = psql(container, (
                f"SELECT map_id || '|' || coalesce((progress_state->>'level')::int, 0) || '|' || "
                f"coalesce(progress_state->'bag'::text, '[]') || '|' || "
                f"(SELECT count(*) FROM position_checkpoints WHERE character_id='{character_id}' "
                f"AND map_id='map.crown_sanctum') FROM characters WHERE character_id='{character_id}'"
            ))
            fields = row.split("|", 3)
            require(len(fields) == 4, f"persisted character row malformed: {row}")
            map_id, level, bag, checkpoints = fields
            require(map_id == "map.crown_sanctum", f"persisted map mismatch for {character_id}: {map_id!r}")
            require(int(level) >= 6, f"persisted fixture level missing for {character_id}: {level}")
            require(int(checkpoints) >= 1, f"sanctum checkpoint missing for {character_id}")
            has_epic = "item.crown_moonspine" in bag
            require(has_epic == (character_id == winner),
                    f"persisted bag mismatch for {character_id}: epic={has_epic} bag={bag}")
            persisted[character_id] = {"map_id": map_id, "level": int(level), "checkpoints": int(checkpoints)}
        logs = await server.logs()
        require("panic:" not in logs and "fatal error:" not in logs, "arena server log contains a panic")
        exit_code = await server.stop()
        require(exit_code == 0 and "world shutdown completed" in await server.logs(),
                "server did not shut down cleanly after arena scenario")
        summary = {
            "result": "pass",
            "players": players,
            "duels": duels,
            "boss": boss,
            "duel_events": receipt.get("duel_events", []),
            "clients": receipt.get("clients", []),
            "metrics": receipt.get("metrics", {}),
            "persisted": {
                "schema_version": schema_version,
                "boss_contributors": [int(value) for value in parts],
                "duel_audits": rows,
                "audit_maps": audit_maps,
                "characters": persisted,
            },
            "fixture": receipt.get("fixture", {}),
        }
        (arena_dir / "summary.json").write_text(
            json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )
        return summary
    finally:
        await server.stop()


async def run(args, output: Path, container: str, database_url: str) -> dict:
    scenarios = {}
    runners = {
        "journey": lambda: scenario_journey(args, output, database_url, container),
        "arena": lambda: scenario_arena(args, output, database_url, container),
    }
    for name in args.scenarios:
        started = time.monotonic()
        print(f"[phase7-check] {name} ...", flush=True)
        try:
            result = await runners[name]()
        except Exception as error:  # noqa: BLE001
            print(f"[phase7-check] {name} FAIL: {error}", flush=True)
            raise
        result["seconds"] = round(time.monotonic() - started, 2)
        scenarios[name] = result
        print(f"[phase7-check] {name} PASS ({result['seconds']}s)", flush=True)
    report = {
        "result": "pass",
        "environment": {
            "timestamp_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
            "godot": args.godot_version,
            "python": platform.python_version(),
            "platform": platform.platform(),
            "kernel": platform.release(),
            "cpu_count": os.cpu_count(),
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
    parser.add_argument("--probe", default="", help="phase7probe binary (required for arena)")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--scenarios", default="journey,arena")
    args = parser.parse_args()
    args.godot = shutil.which(args.godot) or args.godot
    args.content = str(Path(args.content).resolve())
    if args.probe:
        args.probe = shutil.which(args.probe) or str(Path(args.probe).resolve())
    elif "arena" in args.scenarios:
        parser.error("--probe is required for the arena scenario")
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
        print(f"PASS Phase 7 check: {args.output / 'result.json'}")
        return report
    except (OSError, RuntimeError, ScenarioError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        print(f"FAIL Phase 7 check: {error}", file=sys.stderr)
        sys.exit(1)
    finally:
        if container is not None:
            subprocess.run(["docker", "stop", "--time", "2", container],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


if __name__ == "__main__":
    main()
