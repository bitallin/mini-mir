"""Equipment panel end-to-end acceptance check against real Go, PostgreSQL and
Godot.

Flow:
1. Boot a temporary PostgreSQL 16 container and the compiled Go world server.
2. Launch the shipped Godot client (`equipment_smoke.gd --phase=initial`):
   register, enter Embermoon City, claim Quartermaster Bran's supply kit,
   open the character panel, compare/preview/equip armor, dual rings, an
   affix-rolled rare bracer and five more slots, verify stat recomputation and
   world exterior meshes, exercise the level gate, paper-doll unequip, server
   denial paths and confirmed discard while capturing screenshots and frame
   metrics.
3. Stop the server gracefully, assert the PostgreSQL progress JSONB (equipment
   map, affixes, supply flag, discarded medal) and restart the server.
4. Launch the client again (`--phase=resume`) to prove the panel and world
   exterior restore from persisted state, plus a low-quality (`--quality=low`)
   pass and screenshot.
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
    "02_panel_initial",
    "03_preview_armor",
    "04_equipped_armor_panel",
    "05_empty_slot_target",
    "06_dual_rings",
    "07_affix_detail",
    "08_affix_equipped",
    "09_level_gate",
    "10_equipped_selected",
    "11_after_unequip",
    "12_full_loadout_panel",
    "13_world_full_loadout",
    "14_discard_confirm",
]
RESUME_SHOTS = ["20_resumed_panel", "21_resumed_world"]
EXPECTED_EQUIPMENT = {
    "weapon": "starter",
    "armor": "kit.1",
    "helmet": "kit.2",
    "boots": "kit.3",
    "belt": "kit.4",
    "necklace": "kit.5",
    "bracelet_1": "kit.7",
    "bracelet_2": "kit.6",
    "ring_1": "kit.8",
    "ring_2": "kit.9",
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
            "-content", self.args.content,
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
    username = f"equip_{suffix}"
    password = "nightfall1"
    character = f"铸甲{suffix[:4]}"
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
                                     "res://tests/equipment_smoke.gd", 220)
    initial_notes = initial_result.get("notes", {})
    for name in INITIAL_SHOTS:
        image = shots_dir / f"{name}.png"
        require(image.is_file() and image.stat().st_size > 4096, f"initial screenshot missing/tiny: {name}")
    supply = initial_notes.get("supply", {})
    require(supply.get("event", {}).get("reason") == "supplied" and len(supply.get("event", {}).get("items", [])) == 17,
            f"supply kit evidence mismatch: {supply}")
    require(int(supply.get("bag_size", 0)) == 15, f"supply bag size mismatch: {supply}")
    require(len(supply.get("rare_bracer", {}).get("affixes", [])) == 1,
            f"rare bracer affix evidence missing: {supply.get('rare_bracer')}")
    initial = initial_notes.get("initial", {})
    equipment = initial.get("equipment", {})
    require(equipment == EXPECTED_EQUIPMENT, f"initial equipment mismatch: {equipment}")
    require(int(initial.get("world_gear_count", 0)) >= 7 and int(initial.get("preview_gear_count", 0)) >= 7,
            f"gear mesh counts low: world={initial.get('world_gear_count')} preview={initial.get('preview_gear_count')}")
    require("asset.gear_ash_vest" in str(initial.get("world_gear_signature", "")),
            "world exterior signature missing armor")
    events = initial.get("events", {})
    require(events.get("armor", {}).get("slot") == "armor", "armor equip slot evidence missing")
    require(events.get("ring_1", {}).get("slot") == "ring_1" and events.get("ring_2", {}).get("slot") == "ring_2",
            f"dual ring slot evidence missing: {events.get('ring_1')} {events.get('ring_2')}")
    require(events.get("bracer", {}).get("slot") == "bracelet_1" and events.get("bracer", {}).get("item") == "item.emberforged_bracer",
            f"rare bracer equip evidence missing: {events.get('bracer')}")
    require(events.get("unequip", {}).get("slot") == "armor", "unequip event evidence missing")
    require(events.get("discard", {}).get("drop") == "kit.10", "discard event evidence missing")
    require(events.get("level_denial", {}).get("reason") == "level_too_low", "level denial evidence missing")
    require(events.get("wrong_slot", {}).get("reason") == "wrong_slot", "wrong_slot denial evidence missing")
    require(events.get("not_equipped", {}).get("reason") == "not_equipped", "not_equipped denial evidence missing")
    require(len(initial.get("bag", [])) == 14, f"initial bag size mismatch: {len(initial.get('bag', []))}")
    frames = initial.get("world_frames", {})
    panel_frames = initial_notes.get("panel_frames", {})
    require(int(frames.get("count", 0)) > 0 and int(frames.get("peak_draw_calls", 0)) > 0,
            f"world frame metrics missing: {frames}")
    require(int(panel_frames.get("count", 0)) > 0 and int(panel_frames.get("peak_draw_calls", 0)) > 0,
            f"panel frame metrics missing: {panel_frames}")
    renderer = initial_result.get("renderer", {})
    require(renderer.get("method") == "gl_compatibility", f"unexpected renderer: {renderer}")
    print(f"[equipment] initial run PASS ({time.monotonic() - t0:.1f}s, "
          f"panel p95 {panel_frames.get('p95_ms')}ms, peak {panel_frames.get('peak_draw_calls')} draw calls)", flush=True)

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
    persisted_bag = progress.get("bag", [])
    require(len(persisted_bag) == 14, f"persisted bag size mismatch: {len(persisted_bag)}")
    persisted_ids = [entry.get("id") for entry in persisted_bag]
    require(persisted_ids[:10] == ["starter"] + [f"kit.{index}" for index in range(1, 10)],
            f"persisted bag ids mismatch: {persisted_ids}")
    persisted_counts = {
        entry.get("item"): int(entry.get("count", 1))
        for entry in persisted_bag[10:]
    }
    require(persisted_counts == {
        "item.health_potion": 3, "item.greater_potion": 1,
        "item.ember_dust": 2, "item.night_tome": 1,
    }, f"persisted stacked supplies mismatch: {persisted_counts}")
    persisted_bracer = next((entry for entry in persisted_bag if entry.get("id") == "kit.7"), {})
    initial_bracer = next((entry for entry in initial.get("bag", []) if entry.get("id") == "kit.7"), {})
    require(persisted_bracer.get("affixes") == initial_bracer.get("affixes"),
            f"persisted bracer affix mismatch: {persisted_bracer}")
    require(row["map_id"] == "map.embermoon_city", f"persisted map mismatch: {row['map_id']}")
    print("[equipment] PostgreSQL persistence PASS", flush=True)

    restarted_port = await server.start()
    require(restarted_port == server.port, "restarted server moved ports")
    await asyncio.sleep(0.2)
    base_url = f"http://127.0.0.1:{server.port}"
    common_args[0] = f"--server-url={base_url}"
    resume_extra = common_args + [
        f"--dir={resume_dir}",
        f"--shots-dir={shots_dir}",
        "--phase=resume",
    ]
    t1 = time.monotonic()
    resume_result = await run_godot(args, "client-resume", output, resume_extra,
                                    "res://tests/equipment_smoke.gd", 160)
    for name in RESUME_SHOTS:
        image = shots_dir / f"{name}.png"
        require(image.is_file() and image.stat().st_size > 4096, f"resume screenshot missing/tiny: {name}")
    resume_notes = resume_result.get("notes", {})
    resume = resume_notes.get("resume", {})
    require(resume.get("equipment") == EXPECTED_EQUIPMENT, f"resumed equipment mismatch: {resume.get('equipment')}")
    require(len(resume.get("bag", [])) == 14, "resumed bag size mismatch")
    require(int(resume.get("world_gear_count", 0)) >= 7 and int(resume.get("preview_gear_count", 0)) >= 7,
            f"resumed gear mesh counts low: {resume}")
    require("asset.gear_ash_vest" in str(resume.get("preview_gear_signature", "")),
            "resumed preview exterior missing armor")
    print(f"[equipment] resume persistence PASS ({time.monotonic() - t1:.1f}s)", flush=True)

    low_extra = common_args + [
        f"--dir={low_dir}",
        f"--shots-dir={low_shots_dir}",
        "--phase=resume",
        "--quality=low",
    ]
    low_result = await run_godot(args, "client-low", output, low_extra,
                                 "res://tests/equipment_smoke.gd", 160)
    for name in RESUME_SHOTS:
        image = low_shots_dir / f"{name}.png"
        require(image.is_file() and image.stat().st_size > 4096, f"low-quality screenshot missing/tiny: {name}")
    low_notes = low_result.get("notes", {})
    low_resume = low_notes.get("resume", {})
    require(low_resume.get("equipment") == EXPECTED_EQUIPMENT, "low-quality resumed equipment mismatch")
    print("[equipment] low-quality pass PASS", flush=True)

    logs = await server.logs()
    require("panic:" not in logs and "fatal error:" not in logs, "server log contains a panic")
    exit_code = await server.stop()
    require(exit_code == 0 and "world shutdown completed" in await server.logs(),
            "server did not shut down cleanly")
    summary = {
        "result": "pass",
        "shots": {
            "standard": [str(shots_dir / f"{name}.png") for name in INITIAL_SHOTS + RESUME_SHOTS],
            "low": [str(low_shots_dir / f"{name}.png") for name in RESUME_SHOTS],
        },
        "initial": {
            "supply": supply,
            "growth": initial.get("growth"),
            "equipment": equipment,
            "bag": initial.get("bag"),
            "events": events,
            "fill_events": initial.get("fill_events"),
            "world_frames": frames,
            "panel_frames": panel_frames,
            "draw_calls_by_shot": initial_notes.get("draw_calls_by_shot"),
            "audio": initial.get("audio"),
            "renderer": renderer,
        },
        "resume": {
            "growth": resume.get("growth"),
            "equipment": resume.get("equipment"),
            "bag": resume.get("bag"),
            "world_gear_signature": resume.get("world_gear_signature"),
            "preview_gear_signature": resume.get("preview_gear_signature"),
            "frames": resume.get("frames"),
            "renderer": resume_result.get("renderer"),
        },
        "low": {
            "equipment": low_resume.get("equipment"),
            "growth": low_resume.get("growth"),
            "frames": low_resume.get("frames"),
            "renderer": low_result.get("renderer"),
        },
        "persisted": {
            "character_id": row["character_id"],
            "map_id": row["map_id"],
            "equipment": progress.get("equipment"),
            "bag_ids": persisted_ids,
            "supply_kit_granted": progress.get("supply_kit_granted"),
            "rare_bracer": persisted_bracer,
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
        print(f"PASS equipment check: {args.output / 'result.json'} ({report['seconds']}s)")
        return report
    except (OSError, RuntimeError, ScenarioError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        print(f"FAIL equipment check: {error}", file=sys.stderr)
        sys.exit(1)
    finally:
        if container is not None:
            subprocess.run(["docker", "stop", "--time", "2", container],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


if __name__ == "__main__":
    main()
