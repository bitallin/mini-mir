"""Run the Phase 6 quest and automation checks against real Go/PostgreSQL/Godot.

Scenarios:
* quest  one Godot client registers/creates/enters through RealmEntry, walks to
         the NPC and accepts the quest via the HUD, observes the progress line,
         enables auto hunt (server pathing, skill casts, three kills and its own
         drop pickup), takes over manually, returns and completes the quest,
         re-enables auto, then the harness SIGKILLs and restarts the server;
         the client auto-resumes and verifies quest/growth/bag persistence and
         online-only auto reset. PostgreSQL rows and seven Xvfb screenshots are
         checked as evidence
* load   worldload drives account sessions with -pattern auto across multiple
         map slots against a disposable PostgreSQL 16 container and measures
         tick, downstream, pathing/skill/kill/pickup event counts, checkpoints,
         RSS and CPU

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
    "01_quest_npc_available",
    "02_quest_accept_dialogue",
    "03_auto_skill_battle",
    "04_auto_pickup",
    "05_quest_ready_npc",
    "06_quest_completed",
    "07_reconnected_completed",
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
    def __init__(self, args, label: str, output: Path, extra: list[str]):
        self.args = args
        self.label = label
        self.output = output
        self.extra = extra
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
                "--script", "res://tests/phase6_smoke.gd",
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


def psql(container: str, sql: str):
    return subprocess.run(
        ["docker", "exec", container, "psql", "-XAt", "-U", "postgres", "-c", sql],
        check=True, text=True, capture_output=True,
    ).stdout.strip()


async def scenario_quest(args, output: Path, database_url: str, container: str) -> dict:
    require(bool(os.environ.get("DISPLAY")), "quest scenario requires DISPLAY (run under xvfb-run)")
    quest_dir = output / "quest"
    shots_dir = quest_dir / "shots"
    if quest_dir.exists():
        shutil.rmtree(quest_dir)
    shots_dir.mkdir(parents=True, exist_ok=True)
    server = ServerProcess(args, "quest-server", quest_dir, database_url, instances=1)
    client = None
    try:
        port = await server.start()
        suffix = f"{time.time_ns() % 1000000:06d}"
        username = f"quest_{suffix}"
        password = "nightfall1"
        character = "守夜行者"
        server_url = f"http://127.0.0.1:{port}"
        extra = [
            f"--server-url={server_url}",
            f"--username={username}",
            f"--password={password}",
            f"--character={character}",
            f"--dir={quest_dir}",
            f"--shots-dir={shots_dir}",
            f"--result={quest_dir / 'result.json'}",
        ]
        client = ClientProcess(args, "client-quest", quest_dir, extra)
        await client.start()
        ready = await wait_file(quest_dir / "ready-restart.json", "ready-restart receipt", 110.0, client)
        require(ready.get("character_name") == character, "ready-restart character name mismatch")
        require(ready.get("auto_active") is True, "auto hunt was not active before the restart fault")
        require(ready.get("quest", {}).get("status") == "completed", "quest was not completed before restart")
        require(ready.get("quest", {}).get("progress") == [3], "quest progress before restart is not [3]")
        require(len(ready.get("bag_ids", [])) >= 2, "bag did not contain the auto pickup before restart")
        require(int(ready.get("checkpoint", {}).get("revision", 0)) > 0, "turn-in checkpoint revision missing")

        await server.stop("SIGKILL")
        await asyncio.sleep(0.2)
        restarted_port = await server.start()
        require(restarted_port == port, "restarted server moved ports")
        outcome = await client.wait(60.0)
        result = json.loads((quest_dir / "result.json").read_text(encoding="utf-8"))
        require(result.get("result") == "pass" and not result.get("errors"),
                f"quest client failed: {result.get('errors')}")
        notes = result.get("notes", {})
        auto_hunt = notes.get("auto_hunt", {})
        require(auto_hunt.get("done") is True, "auto hunt did not finish")
        require(float(auto_hunt.get("hunt_seconds", 0.0)) > 0.0, "auto hunt duration missing")
        require(auto_hunt.get("left_camp") is True, "auto hunt stayed at camp")
        require(int(auto_hunt.get("skill_swings", 0)) >= 1, "auto hunt recorded no skill swings")
        require(bool(auto_hunt.get("saw_hud_cooldown")), "skill cooldown was not reflected on the HUD")
        pickup = auto_hunt.get("pickup", {})
        require(pickup.get("item") == "item.lost_moonspine", "auto pickup item mismatch")
        require(bool(pickup.get("request_id")), "auto pickup request id missing")
        require(bool(pickup.get("bag_seen")), "auto pickup did not appear in the bag")
        require(len(pickup.get("bag_ids_after", [])) >= 2, "auto pickup bag size not recorded")
        takeover = notes.get("takeover", {})
        require(takeover.get("auto_active") is False and takeover.get("hud_auto_active") is False,
                "manual takeover did not stop auto")
        require(float(takeover.get("moved_m", 0.0)) > 0.25, "manual takeover did not move the character")
        turnin = notes.get("turnin", {})
        require(int(turnin.get("amount", 0)) == 100 and int(turnin.get("xp_events_total", 0)) == 100,
                f"turn-in reward mismatch: {turnin}")
        restored = notes.get("restored", {})
        require(int(restored.get("recovery_ms", 0)) > 0, "reconnect recovery time missing")
        require(restored.get("auto_active") is False, "auto hunt persisted across restart")
        require(bool(restored.get("hud", {}).get("auto_active")) is False, "HUD auto flag persisted across restart")
        require(int(restored.get("self_skill_cd", -1)) == 0, "skill cooldown persisted across restart")
        require(restored.get("quest", {}).get("status") == "completed" and restored.get("quest", {}).get("progress") == [3],
                f"quest persisted incorrectly: {restored.get('quest')}")
        require(restored.get("hud", {}).get("quest_state", {}).get("status") == "completed",
                "HUD quest tracker did not restore completed")
        require(restored.get("hud", {}).get("quest_marker") == "", "completed quest marker returned after restart")
        growth_before = restored.get("growth_before_restart", {})
        growth_after = restored.get("growth", {})
        for key in ("level", "xp", "xp_next", "attack", "equipped"):
            require(growth_after.get(key) == growth_before.get(key),
                    f"growth field {key} changed across restart: {growth_after.get(key)} vs {growth_before.get(key)}")
        require(restored.get("bag_after_restart") == restored.get("bag_ids"),
                "bag receipt mismatch after restart")
        require(len(restored.get("bag_ids", [])) >= 2, "auto pickup bag lost across restart")
        saved = restored.get("saved_checkpoint", {})
        restored_position = restored.get("position", [0.0, 0.0])
        require(abs(float(saved.get("x", -999.0)) - float(restored_position[0])) < 0.16 and
                abs(float(saved.get("z", -999.0)) - float(restored_position[1])) < 0.16,
                f"restored position diverged from checkpoint: {restored_position} vs {saved}")
        frame_time = auto_hunt.get("frame_time", {})
        require(int(frame_time.get("count", 0)) > 0, "auto hunt frame-time samples missing")
        require(int(frame_time.get("peak_draw_calls", 0)) > 0, "auto hunt draw-call sample missing")
        shots = notes.get("screenshots", [])
        for name in REQUIRED_SHOTS:
            require(name in shots, f"client did not record screenshot {name}")
            image = shots_dir / f"{name}.png"
            require(image.is_file() and image.stat().st_size > 4096, f"missing or tiny screenshot {name}")
        for name in shots_dir.glob("*.png"):
            require(name.stem in REQUIRED_SHOTS, f"unexpected screenshot {name.name}")

        character_id = str(restored.get("self_id", ""))
        require(re.fullmatch(r"[0-9a-fA-F-]{36}", character_id) is not None, "invalid character id format")
        quest_row = psql(
            container,
            "SELECT coalesce(quest_state->'quests'->'quest.ashroad_vigil'->>'status','') || '|' || "
            "coalesce(quest_state->'quests'->'quest.ashroad_vigil'->'progress'->>0,'') "
            f"FROM characters WHERE character_id='{character_id}'",
        )
        require(quest_row == "completed|3", f"persisted quest_state mismatch: {quest_row!r}")
        progress_row = psql(
            container,
            f"SELECT coalesce(progress_state->>'level','0') || '|' || coalesce(progress_state->'bag','[]')::text "
            f"FROM characters WHERE character_id='{character_id}'",
        )
        level_text, _, bag_text = progress_row.partition("|")
        require(int(level_text or 0) >= 1, f"persisted level invalid: {progress_row!r}")
        bag = json.loads(bag_text)
        items = [entry.get("item") for entry in bag if isinstance(entry, dict)]
        require("item.moss_iron_spear" in items and "item.lost_moonspine" in items,
                f"persisted bag missing starter or auto pickup: {items}")
        schema_version = int(psql(container, "SELECT max(version) FROM schema_migrations"))
        require(schema_version >= 5, f"schema version is {schema_version}, expected >= 5")
        quest_checkpoints = int(psql(
            container,
            f"SELECT count(*) FROM position_checkpoints WHERE character_id='{character_id}' AND quest_state IS NOT NULL",
        ))
        require(quest_checkpoints > 0, "no checkpoint carried quest_state")
        logs = await server.logs()
        require("panic:" not in logs and "fatal error:" not in logs, "server log contains a panic")
        exit_code = await server.stop()
        require(exit_code == 0 and "world shutdown completed" in await server.logs(),
                "server did not shut down cleanly after the quest scenario")
        log = await read_text(client.log_path)
        require(not ERROR_RE.search(log), "quest client log contains Godot errors")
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
            "auto_hunt": auto_hunt,
            "takeover": takeover,
            "turnin": turnin,
            "accept": notes.get("accept", {}),
            "skill_denial": notes.get("skill_denial", {}),
            "restored": {
                "recovery_ms": restored.get("recovery_ms"),
                "position": restored.get("position"),
                "saved_checkpoint": restored.get("saved_checkpoint"),
                "auto_active": restored.get("auto_active"),
                "self_skill_cd": restored.get("self_skill_cd"),
                "quest": restored.get("quest"),
                "growth": growth_after,
                "bag_ids": restored.get("bag_ids"),
                "old_instance": restored.get("old_instance"),
                "instance_id": restored.get("instance_id"),
            },
            "persisted": {
                "schema_version": schema_version,
                "quest_state": quest_row,
                "level": int(level_text),
                "bag_items": items,
                "quest_checkpoints": quest_checkpoints,
            },
            "frame_time": frame_time,
            "renderer": result.get("renderer", {}),
            "client": outcome,
        }
        (quest_dir / "summary.json").write_text(
            json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )
        return summary
    finally:
        if client is not None:
            await client.terminate()
        await server.stop()


def run_worldload(command: list[str], env: dict) -> dict:
    completed = subprocess.run(command, text=True, capture_output=True, env=env, timeout=240)
    if completed.returncode != 0:
        raise ScenarioError(
            f"worldload failed ({completed.returncode}):\n{completed.stdout[-2500:]}\n{completed.stderr[-2500:]}"
        )
    return {"stdout": completed.stdout.strip(), "stderr": completed.stderr.strip()}


async def scenario_load(args, output: Path, database_url: str, container: str) -> dict:
    load_dir = output / "load"
    load_dir.mkdir(parents=True, exist_ok=True)
    report_path = load_dir / f"auto-load-{args.load_sessions}.json"
    environment = os.environ.copy()
    environment.pop("DATABASE_URL", None)
    probe = subprocess.run(
        ["docker", "exec", container, "psql", "-XAt", "-U", "postgres", "-c", "SELECT count(*) FROM characters"],
        text=True, capture_output=True,
    )
    before_chars = int(probe.stdout.strip()) if probe.returncode == 0 else 0
    command = [
        str(Path(args.worldload).resolve()),
        "-server", str(Path(args.server).resolve()),
        "-content", str(Path(args.content).resolve()),
        "-database-url", database_url,
        "-sessions", str(args.load_sessions),
        "-instances", str(args.load_instances),
        "-map", "map.nightfall_ashroad",
        "-accounts",
        "-pattern", "auto",
        "-warmup", args.load_warmup,
        "-duration", args.load_duration,
        "-stagger", "350ms",
        "-output", str(report_path.resolve()),
    ]
    result = await asyncio.to_thread(run_worldload, command, environment)
    report = json.loads(report_path.read_text(encoding="utf-8"))
    require(report.get("accounts") is True and report.get("persistence") == "postgres" and report.get("pattern") == "auto",
            "load did not run in postgres account auto pattern mode")
    require(report["sessions"] == args.load_sessions and report["requested"] == args.load_sessions,
            f"expected {args.load_sessions} accepted sessions: {report['sessions']}")
    require(not report.get("rejected"), f"unexpected rejections: {report.get('rejected')}")
    slots = {int(key): value for key, value in report["instance_slots"].items()}
    require(sum(slots.values()) == args.load_sessions, f"slot counts do not sum to sessions: {slots}")
    require(all(1 <= count <= 24 for count in slots.values()), f"a map exceeded 24 players: {slots}")
    require(len(slots) == args.load_instances, f"{args.load_sessions} sessions did not use {args.load_instances} slots: {slots}")
    tick = report["server"]["tick"]
    require(tick["p95_ms"] <= 25.0 and tick["p99_ms"] <= 45.0, f"tick budget exceeded: {tick}")
    downstream = report["snapshots"]["downstream_kib_s"]["p95"]
    # Phase 5's 20 KiB/s normal-interest target was measured with spread loop
    # movement (about 7.5 visible players). This scenario stacks up to 24 auto
    # hunters on the same pack in every slot, so it is a dense combat stress
    # guard; the report records the normal target comparison explicitly.
    require(downstream <= 100.0, f"dense auto downstream p95 exceeded 100 KiB/s: {downstream}")
    auto = report.get("auto", {})
    require(int(auto.get("auto_events_enabled", 0)) >= args.load_sessions,
            f"not every session enabled auto: {auto}")
    require(int(auto.get("skill_swings", 0)) > 0, f"auto load recorded no skill casts: {auto}")
    require(int(auto.get("kills", 0)) > 0, f"auto load recorded no kills: {auto}")
    require(int(auto.get("pickups", 0)) > 0, f"auto load recorded no pickups: {auto}")
    require(int(auto.get("clients_with_kill", 0)) > 0 and int(auto.get("clients_with_pickup", 0)) > 0,
            f"auto load had no active hunters: {auto}")
    checkpoints = report["server"].get("checkpoints")
    require(isinstance(checkpoints, dict) and checkpoints["queued"] > 0 and checkpoints["failed"] == 0,
            f"checkpoint metrics missing or failed: {checkpoints}")
    require(report["server"]["shutdown_clean"] is True, "server did not shut down cleanly after load")
    after_chars = int(psql(container, "SELECT count(*) FROM characters"))
    checkpoints_rows = int(psql(container, "SELECT count(*) FROM position_checkpoints"))
    ownership_slots = int(psql(
        container, "SELECT count(*) FROM world_ownership WHERE map_id = 'map.nightfall_ashroad'"
    ))
    stored_pickups = int(psql(
        container,
        "SELECT count(*) FROM characters WHERE progress_state->'bag' @> '[{\"item\":\"item.lost_moonspine\"}]'::jsonb",
    ))
    require(after_chars - before_chars >= args.load_sessions, "account sessions did not persist characters")
    require(checkpoints_rows > 0 and ownership_slots >= args.load_instances, "PostgreSQL rows missing after load")
    require(stored_pickups > 0, "auto pickups did not persist into character bags")
    summary = {
        "result": "pass",
        "sessions": report["sessions"],
        "slots": slots,
        "auto": auto,
        "snapshots": report["snapshots"],
        "normal_downstream_budget_kib_s": 20.0,
        "normal_downstream_budget_met": downstream <= 20.0,
        "tick": tick,
        "checkpoints": checkpoints,
        "peak_rss_kib": report["server"]["peak_rss_kib"],
        "cpu_seconds_measure": report["server"]["cpu_seconds_measure"],
        "characters_before": before_chars,
        "characters_after": after_chars,
        "checkpoint_rows": checkpoints_rows,
        "ownership_slots": ownership_slots,
        "characters_with_stored_auto_pickup": stored_pickups,
        "stdout": result["stdout"],
    }
    (load_dir / "summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    return summary


async def run(args, output: Path, container: str, database_url: str) -> dict:
    scenarios = {}
    runners = {
        "quest": lambda: scenario_quest(args, output, database_url, container),
        "load": lambda: scenario_load(args, output, database_url, container),
    }
    for name in args.scenarios:
        started = time.monotonic()
        print(f"[phase6-check] {name} ...", flush=True)
        try:
            result = await runners[name]()
        except Exception as error:  # noqa: BLE001
            print(f"[phase6-check] {name} FAIL: {error}", flush=True)
            raise
        result["seconds"] = round(time.monotonic() - started, 2)
        scenarios[name] = result
        print(f"[phase6-check] {name} PASS ({result['seconds']}s)", flush=True)
    report = {
        "result": "pass",
        "environment": {
            "timestamp_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
            "godot": args.godot_version,
            "python": platform.python_version(),
            "platform": platform.platform(),
            "kernel": platform.release(),
            "cpu_count": os.cpu_count(),
            "load_sessions": args.load_sessions,
            "load_instances": args.load_instances,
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
    parser.add_argument("--scenarios", default="quest,load")
    parser.add_argument("--load-sessions", type=int, default=64)
    parser.add_argument("--load-instances", type=int, default=3)
    parser.add_argument("--load-warmup", default="10s")
    parser.add_argument("--load-duration", default="15s")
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
        print(f"PASS Phase 6 check: {args.output / 'result.json'}")
        return report
    except (OSError, RuntimeError, ScenarioError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        print(f"FAIL Phase 6 check: {error}", file=sys.stderr)
        sys.exit(1)
    finally:
        if container is not None:
            subprocess.run(["docker", "stop", "--time", "2", container],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


if __name__ == "__main__":
    main()
