"""
Warrior combat kit end-to-end acceptance check against real Go, PostgreSQL and
Godot.

Flow:
1. Boot a temporary PostgreSQL 16 container and the compiled Go world server.
2. Launch the shipped Godot client (`warrior_smoke.gd --phase=initial`): claim
   the supply kit, salvage spare gear, consume the Night Tome, learn 攻杀剑术,
   战意, 半月弯刀 and 刺杀剑术 through the character panel, equip the quickbar,
   enter Embermoon Wilds and exercise every new skill against live monsters
   while capturing real screenshots and frame/draw-call metrics:
   战意 toggle on/off/on, 半月弯刀, 刺杀剑术, 攻杀剑术 proc, 野蛮冲撞 dash+stun,
   烈火剑法 imbue/aura/detonation/splash, 开天斩 armor_break + amplified hit,
   逐日剑法 sun_scorch + amplified fire hit, then return to the city.
3. Stop the server gracefully, assert the PostgreSQL progress JSONB (level,
   skills, toggles, quickbar, currencies, equipment, map) and restart it.
4. Launch the client again (`--phase=resume`) to prove every skill and the
   persisted 战意 toggle restore and remain live-controllable, plus a
   low-quality (`--quality=low`) pass and screenshots.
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

ERROR_RE = re.compile(r"SCRIPT ERROR|^ERROR:|^Parse Error:|SHADER ERROR", re.MULTILINE)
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
WARRIOR_SKILLS = [
    "skill.slaughter_sword", "skill.battle_trance", "skill.half_moon", "skill.pierce_thrust",
    "skill.fire_sword", "skill.wild_charge", "skill.sky_cleave", "skill.sun_chase",
]
INITIAL_SHOTS = [
    "00_city_start", "01_skills_initial", "02_skill_toggle_detail", "03_skill_fire_sword_locked",
    "04_skills_learned_quickbar", "05_trance_on", "06_half_moon_vfx", "07_pierce_vfx",
    "08_wild_charge_dash", "09_wild_charge_impact", "10_fire_blade_aura", "11_fire_blade_burst",
    "12_sky_cleave_vfx", "13_sun_chase_vfx", "13b_combo_finisher", "14_city_skills_final",
    "15_city_final",
]
RESUME_SHOTS = [
    "30_resumed_world", "31_resumed_skills", "32_resumed_toggle_off", "33_resumed_toggle_on",
]
AUDIO_CLIPS = [
    "warrior_trance", "warrior_half_moon", "warrior_pierce", "warrior_slaughter",
    "warrior_charge", "warrior_stun", "warrior_fire_sword", "warrior_fire_burst",
    "warrior_sky_cleave", "warrior_sun_chase",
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
            raise ScenarioError(f"{label}: Godot timed out after {timeout}s\n{(await read_text(log_path))[-4000:]}")
    log_text = await read_text(log_path)
    require(code == 0, f"{label}: Godot exited {code}\n{log_text[-4000:]}")
    require(not ERROR_RE.search(log_text), f"{label}: Godot log contains errors\n{log_text[-4000:]}")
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
    username = f"war_{suffix}"
    password = "nightfall1"
    character = f"战魂{suffix[:4]}"
    common_args = [
        f"--server-url={base_url}",
        f"--username={username}",
        f"--password={password}",
        f"--character={character}",
    ]
    initial_extra = common_args + [f"--dir={initial_dir}", f"--shots-dir={shots_dir}", "--phase=initial"]
    t0 = time.monotonic()
    initial_result = await run_godot(args, "client-initial", output, initial_extra,
                                     "res://tests/warrior_smoke.gd", 520)
    initial_notes = initial_result.get("notes", {})
    initial = initial_notes.get("initial", {})
    for name in INITIAL_SHOTS:
        image = shots_dir / f"{name}.png"
        require(image.is_file() and image.stat().st_size > 4096, f"initial screenshot missing/tiny: {name}")
    require(int(initial.get("level", 0)) == 5, f"initial level mismatch: {initial.get('level')}")
    learned = initial.get("learned", {})
    for skill_id in WARRIOR_SKILLS + ["skill.flame_wheel"]:
        require(int(learned.get(skill_id, 0)) >= 1, f"initial missing learned skill {skill_id}: {learned}")
    require(initial.get("toggles") == {"skill.battle_trance": True},
            f"initial toggles mismatch: {initial.get('toggles')}")
    require(initial.get("quickbar") == ["skill.flame_wheel", "skill.half_moon", "skill.pierce_thrust", "skill.battle_trance"],
            f"initial quickbar mismatch: {initial.get('quickbar')}")
    require(int(initial.get("gold", -1)) == 24 and int(initial.get("moon_essence", -1)) == 2,
            f"initial currencies mismatch: {initial.get('gold')} {initial.get('moon_essence')}")
    require(int(initial.get("skill_points", -1)) == 3, f"initial skill points mismatch: {initial.get('skill_points')}")
    half_moon = initial.get("half_moon", {})
    require(int(half_moon.get("swing", {}).get("amount", 0)) > 0 and half_moon.get("hit", {}).get("skill") == "skill.half_moon",
            f"half_moon evidence mismatch: {half_moon}")
    pierce = initial.get("pierce", {})
    require(int(pierce.get("swing", {}).get("amount", 0)) > 0 and pierce.get("hit", {}).get("skill") == "skill.pierce_thrust",
            f"pierce evidence mismatch: {pierce}")
    combo = initial.get("combo", {})
    require(len(combo.get("swings", [])) == 3, f"basic combo swings missing: {combo}")
    combo_actions = combo.get("actions", [])
    require(len(combo_actions) == 3 and all(action == "attack_overhead" for action in combo_actions),
            f"basic swings must all play the unified attack_overhead clip: {combo_actions}")
    buffered = initial.get("buffer_follow_up", {})
    require(buffered.get("second", {}).get("skill") == "skill.pierce_thrust",
            f"buffered follow-up swing missing: {buffered}")
    require(int(buffered.get("hit", {}).get("tick", 0)) > 0, f"buffered setup impact missing: {buffered}")
    require(int(buffered.get("saved_ticks", 0)) >= 1, f"buffered follow-up did not cut recovery: {buffered}")
    buffered_actions = buffered.get("actions", [])
    require(len(buffered_actions) == 2 and all(action == "attack_overhead" for action in buffered_actions),
            f"buffered attack skills must reuse attack_overhead: {buffered_actions}")
    feel = initial.get("feel", {})
    require(int(feel.get("hitstop", 0)) > 0, f"hit-stop never requested: {feel}")
    require(int(feel.get("trails", 0)) > 0, f"3D weapon trails never spawned: {feel}")
    require(int(feel.get("impacts", 0)) > 0, f"impact flashes never spawned: {feel}")
    require(int(feel.get("afterimages", 0)) > 0, f"afterimages never spawned: {feel}")
    require(len(feel.get("trail_delays", [])) > 0, f"trail timing samples missing: {feel}")
    feel_combo_actions = feel.get("combo_actions", [])
    require(len(feel_combo_actions) == 3 and all(action == "attack_overhead" for action in feel_combo_actions),
            f"feel log basic swings must all be attack_overhead: {feel_combo_actions}")
    skill_actions = set(feel.get("skill_actions", []))
    required_skill_actions = {"attack_overhead", "skill_wild_charge"}
    missing_actions = sorted(required_skill_actions - skill_actions)
    require(not missing_actions, f"feel log missing skill clips: {missing_actions} (seen {sorted(skill_actions)})")
    retired = {"attack_combo_a", "attack_combo_b", "attack_combo_c", "skill_flame_wheel", "skill_half_moon",
               "skill_pierce_thrust", "skill_fire_sword", "skill_sky_cleave", "skill_sun_chase", "skill_moon_cleave"}
    leaked = sorted(retired & (skill_actions | set(feel_combo_actions)))
    require(not leaked, f"retired per-skill/combo clips still played: {leaked}")
    proc = initial.get("slaughter_proc", {})
    require(proc.get("skill") == "skill.slaughter_sword" and proc.get("reason") == "proc" and int(proc.get("amount", 0)) > 0,
            f"slaughter proc evidence mismatch: {proc}")
    charge = initial.get("wild_charge", {})
    require(charge.get("hit", {}).get("skill") == "skill.wild_charge", f"wild_charge hit missing: {charge}")
    require(charge.get("stun", {}).get("duration_ticks") == 20, f"wild_charge stun missing: {charge}")
    start_pos, end_pos = charge.get("from", [0, 0]), charge.get("to", [0, 0])
    require(((start_pos[0] - end_pos[0]) ** 2 + (start_pos[1] - end_pos[1]) ** 2) ** 0.5 >= 0.8,
            f"wild_charge dash distance insufficient: {charge}")
    fire = initial.get("fire_blade", {})
    require(fire.get("buff", {}).get("buff") == "buff.fire_blade", f"fire_blade buff missing: {fire}")
    require(fire.get("proc", {}).get("reason") == "fire_blade" and int(fire.get("proc", {}).get("amount", 0)) > 0,
            f"fire_blade detonation missing: {fire}")
    require(fire.get("consumed", {}).get("buff") == "buff.fire_blade", f"fire_blade consume missing: {fire}")
    require(fire.get("splash", {}).get("reason") == "splash" and int(fire.get("splash", {}).get("amount", 0)) > 0,
            f"fire_blade splash missing: {fire}")
    sky = initial.get("sky_cleave", {})
    require(sky.get("hit", {}).get("skill") == "skill.sky_cleave", f"sky_cleave hit missing: {sky}")
    require(sky.get("armor_break", {}).get("buff") == "debuff.armor_break"
            and int(sky.get("armor_break", {}).get("duration_ticks", 0)) == 160,
            f"sky_cleave armor_break missing: {sky}")
    require(sky.get("follow_up", {}).get("skill") == "skill.pierce_thrust"
            and int(sky.get("follow_up", {}).get("amount", 0)) == int(sky.get("follow_up_expected", -1)),
            f"armor_break amplified follow-up mismatch: {sky}")
    sun = initial.get("sun_chase", {})
    require(sun.get("hit", {}).get("skill") == "skill.sun_chase", f"sun_chase hit missing: {sun}")
    require(sun.get("scorch", {}).get("buff") == "debuff.sun_scorch"
            and int(sun.get("scorch", {}).get("duration_ticks", 0)) == 140,
            f"sun_chase scorch missing: {sun}")
    require(sun.get("follow_up", {}).get("skill") == "skill.flame_wheel"
            and int(sun.get("follow_up", {}).get("amount", 0)) == int(sun.get("follow_up_expected", -1)),
            f"sun_scorch amplified follow-up mismatch: {sun}")
    audio_clips = set(initial.get("audio_clips", []))
    missing_audio = [clip for clip in AUDIO_CLIPS if clip not in audio_clips]
    require(not missing_audio, f"missing warrior audio cues: {missing_audio}")
    world_frames = initial.get("world_frames", {})
    require(int(world_frames.get("count", 0)) > 0 and int(world_frames.get("peak_draw_calls", 0)) > 0,
            f"world frame metrics missing: {world_frames}")
    renderer = initial_result.get("renderer", {})
    require(renderer.get("method") == "gl_compatibility", f"unexpected renderer: {renderer}")
    print(f"[warrior] initial run PASS ({time.monotonic() - t0:.1f}s, peak {world_frames.get('peak_draw_calls')} draw calls, "
          f"p95 {world_frames.get('p95_ms')}ms)", flush=True)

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
    require(row["map_id"] == "map.embermoon_city", f"persisted map mismatch: {row['map_id']}")
    require(int(progress.get("level", 0)) == 5, f"persisted level mismatch: {progress.get('level')}")
    p_skills = progress.get("skills", {})
    for skill_id in WARRIOR_SKILLS:
        require(int(p_skills.get(skill_id, 0)) >= 1, f"persisted missing skill {skill_id}: {p_skills}")
    require(progress.get("toggles") == {"skill.battle_trance": True},
            f"persisted toggles mismatch: {progress.get('toggles')}")
    require(progress.get("quickbar") == ["skill.flame_wheel", "skill.half_moon", "skill.pierce_thrust", "skill.battle_trance"],
            f"persisted quickbar mismatch: {progress.get('quickbar')}")
    require(progress.get("currencies") == {"gold": 24, "moon_essence": 2},
            f"persisted currencies mismatch: {progress.get('currencies')}")
    require(progress.get("equipment") == {"weapon": "starter", "armor": "kit.1"},
            f"persisted equipment mismatch: {progress.get('equipment')}")
    require(int(progress.get("skill_points", -1)) == 3, f"persisted skill points mismatch: {progress.get('skill_points')}")
    print("[warrior] PostgreSQL persistence PASS", flush=True)

    restarted_port = await server.start()
    require(restarted_port == server.port, "restarted server moved ports")
    await asyncio.sleep(0.2)
    base_url = f"http://127.0.0.1:{server.port}"
    common_args[0] = f"--server-url={base_url}"
    resume_extra = common_args + [f"--dir={resume_dir}", f"--shots-dir={shots_dir}", "--phase=resume"]
    t1 = time.monotonic()
    resume_result = await run_godot(args, "client-resume", output, resume_extra,
                                    "res://tests/warrior_smoke.gd", 220)
    for name in RESUME_SHOTS:
        image = shots_dir / f"{name}.png"
        require(image.is_file() and image.stat().st_size > 4096, f"resume screenshot missing/tiny: {name}")
    resume = resume_result.get("notes", {}).get("resume", {})
    require(int(resume.get("growth", {}).get("level", 0)) == 5, f"resumed level mismatch: {resume.get('growth', {}).get('level')}")
    require(resume.get("toggles") == {"skill.battle_trance": True}, f"resumed toggles mismatch: {resume.get('toggles')}")
    require(int(resume.get("attack_on", 0)) - int(resume.get("attack_off", 0)) == 10,
            f"resumed toggle stat delta mismatch: {resume.get('attack_on')} {resume.get('attack_off')}")
    require(resume.get("low_quality") is False, "standard resume unexpectedly ran in low quality")
    for skill_id in WARRIOR_SKILLS:
        require(int((resume.get("skills", {}) or {}).get(skill_id, 0)) >= 1, f"resumed missing skill {skill_id}")
    require(int(resume.get("frames", {}).get("peak_draw_calls", 0)) > 0, "resumed frame metrics missing")
    print(f"[warrior] resume persistence PASS ({time.monotonic() - t1:.1f}s)", flush=True)

    low_extra = common_args + [f"--dir={low_dir}", f"--shots-dir={low_shots_dir}", "--phase=resume", "--quality=low"]
    low_result = await run_godot(args, "client-low", output, low_extra,
                                 "res://tests/warrior_smoke.gd", 220)
    for name in RESUME_SHOTS:
        image = low_shots_dir / f"{name}.png"
        require(image.is_file() and image.stat().st_size > 4096, f"low-quality screenshot missing/tiny: {name}")
    low_resume = low_result.get("notes", {}).get("resume", {})
    require(low_resume.get("low_quality") is True, "low-quality run did not enable low quality mode")
    require(low_resume.get("toggles") == {"skill.battle_trance": True}, f"low-quality toggles mismatch: {low_resume.get('toggles')}")
    require(int(low_resume.get("growth", {}).get("level", 0)) == 5, "low-quality resumed level mismatch")
    print("[warrior] low-quality pass PASS", flush=True)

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
        "initial": initial,
        "resume": resume,
        "low": low_resume,
        "persisted": {
            "character_id": row["character_id"],
            "map_id": row["map_id"],
            "level": progress.get("level"),
            "xp": progress.get("xp"),
            "skills": p_skills,
            "skill_points": progress.get("skill_points"),
            "quickbar": progress.get("quickbar"),
            "toggles": progress.get("toggles"),
            "currencies": progress.get("currencies"),
            "equipment": progress.get("equipment"),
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
        print(f"PASS warrior check: {args.output / 'result.json'} ({report['seconds']}s)")
        return report
    except (OSError, RuntimeError, ScenarioError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        print(f"FAIL warrior check: {error}", file=sys.stderr)
        sys.exit(1)
    finally:
        if container is not None:
            subprocess.run(["docker", "stop", "--time", "2", container],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


if __name__ == "__main__":
    main()
