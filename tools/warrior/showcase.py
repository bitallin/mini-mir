"""Real-server warrior art/animation showcase recording.

Boots the real PostgreSQL 16 + compiled Go world server, drives the shipped
Godot client through real registration/login, touch input and the combat
stage, and records deterministic PNG movie frames (Godot Movie Maker) for:

  1. solo    - 8-direction basic attacks (VFX on + VFX off) and the A/B/C
               continuous combo with the starter spear in Embermoon City.
  2. weapons - continuous combo + skills with injected light/heavy weapons
               (Lost Moonspine, Glacier Greatsword) equipped by the server.
  3. wilds   - portal travel to Embermoon Wilds and multi-monster group combat
               with skills, combos, hit-stop, impacts and blade trails.

The driver cuts PNG frame ranges using the markers written by
tests/warrior_showcase.gd, encodes web-friendly clips (when an encoder is
available) and writes a summary JSON with frame markers, feel stats and
render metrics.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import re
import shutil
import subprocess
import sys
import time
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check as base

# Fixed movie FPS per phase, tuned to the measured software-raster wall rate
# at 960x540 so movie time stays within ~5% of wall time (AV sync).
PHASE_FPS = {"solo": 10, "weapons_light": 9, "wilds": 10, "weapons_heavy": 9}


def phase_movie_fps(args, label: str) -> int:
    return args.movie_fps if args.movie_fps > 0 else PHASE_FPS.get(label, 10)


async def run_phase(args, label: str, extra: list[str], output: Path, movie_dir: Path | None,
                    timeout: float) -> dict:
    env = base.client_env(output, label)
    log_path = output / f"{label}.log"
    result_path = output / f"{label}.json"
    command = [
        args.godot,
        "--audio-driver", "Dummy",
        "--rendering-method", "gl_compatibility",
        "--path", args.project,
    ]
    fps = phase_movie_fps(args, label)
    if movie_dir is not None:
        if movie_dir.exists():
            shutil.rmtree(movie_dir)
        movie_dir.mkdir(parents=True, exist_ok=True)
        command += ["--write-movie", str(movie_dir / "movie.avi"), "--fixed-fps", str(fps)]
    else:
        command += ["--max-fps", "60", "--resolution", args.movie_size]
    command += ["--script", "res://tests/warrior_showcase.gd", "--", *extra, f"--result={result_path}"]
    started = time.monotonic()
    with log_path.open("w", encoding="utf-8") as log:
        proc = await asyncio.create_subprocess_exec(*command, stdout=log, stderr=asyncio.subprocess.STDOUT, env=env)
        try:
            code = await asyncio.wait_for(proc.wait(), timeout=timeout)
        except asyncio.TimeoutError:
            proc.kill()
            await proc.wait()
            raise base.ScenarioError(f"{label}: Godot timed out after {timeout}s\n{(await base.read_text(log_path))[-4000:]}")
    elapsed = time.monotonic() - started
    log_text = await base.read_text(log_path)
    base.require(code == 0, f"{label}: Godot exited {code}\n{log_text[-4000:]}")
    base.require(not base.ERROR_RE.search(log_text), f"{label}: Godot log contains errors\n{log_text[-4000:]}")
    base.require(result_path.is_file(), f"{label}: missing result receipt")
    result = json.loads(result_path.read_text(encoding="utf-8"))
    base.require(result.get("result") == "pass" and not result.get("errors"),
                 f"{label}: result failed: {result.get('errors')}")
    result["movie"] = movie_stats(movie_dir, elapsed, fps if movie_dir else 0.0, log_text)
    return result


def movie_stats(movie_dir: Path | None, elapsed: float, fixed_fps: float, log_text: str) -> dict:
    if movie_dir is None or not movie_dir.exists():
        return {"frames": 0, "wall_s": round(elapsed, 2), "fixed_fps": 0.0}
    movie = movie_dir / "movie.avi"
    count = re.search(r"(\d+)\s+frames at", log_text)
    size = re.search(r"recording movie in (\d+)[x×](\d+)", log_text)
    clock = re.search(r"recorded in (\d+):(\d+):(\d+)", log_text)
    frames = int(count.group(1)) if count else 0
    width, height = (int(size.group(1)), int(size.group(2))) if size else (0, 0)
    recorded_s = (int(clock.group(1)) * 3600 + int(clock.group(2)) * 60 + int(clock.group(3))) if clock else elapsed
    recorded_s = max(0.001, float(recorded_s))
    movie_s = frames / max(0.001, fixed_fps)
    wall_fps = frames / recorded_s
    return {
        "file": str(movie),
        "frames": frames,
        "width": width,
        "height": height,
        "wall_s": round(elapsed, 2),
        "recorded_s": round(recorded_s, 2),
        "wall_fps": round(wall_fps, 2),
        "fixed_fps": fixed_fps,
        "movie_s": round(movie_s, 2),
        "real_time_ratio": round(movie_s / recorded_s, 3),
    }


def encode_clip(args, movie_path: Path, out_path: Path, fps: int, width: int, height: int,
                start: int, count: int) -> dict | None:
    blender = shutil.which(args.blender) or args.blender
    if not blender or not movie_path.is_file() or start < 0 or count <= 0 or width <= 0 or height <= 0:
        return None
    root = Path(__file__).resolve().parents[2]
    command = [
        blender, "--background", "--factory-startup", "--python-exit-code", "1",
        "--python", str(root / "tools" / "warrior" / "encode_clip.py"), "--",
        "--movie", str(movie_path), "--out", str(out_path), "--fps", str(fps),
        "--width", str(width), "--height", str(height), "--start", str(start), "--count", str(count),
    ]
    out_path.parent.mkdir(parents=True, exist_ok=True)
    completed = subprocess.run(command, capture_output=True, text=True, timeout=900)
    if completed.returncode != 0 or not out_path.is_file():
        print(f"[showcase] encode failed for {out_path.name}: {completed.stderr[-400:] or completed.stdout[-400:]}",
              flush=True)
        return None
    return {"file": str(out_path.name), "bytes": out_path.stat().st_size,
            "frames": count, "fps": fps, "start": start}


def clip_ranges(result: dict, movie_frames: int, offset: int) -> list[dict]:
    notes = result.get("notes", {})
    markers = notes.get("markers", {})
    phase = result.get("phase") or notes.get("phase", "")
    if phase == "solo":
        specs = [
            ("portal_travel", "portal_start", "portal_end"),
            ("directions_vfx_on", "directions_start", "directions_end"),
            ("directions_vfx_off", "vfx_off_start", "vfx_off_end"),
            ("combo_continuous", "combo_start", "combo_end"),
        ]
    elif phase == "weapons":
        specs = [
            ("combo", "combo_start", "combo_end"),
            ("skills", "skill_start", "skill_end"),
        ]
    elif phase == "wilds":
        specs = [
            ("pack_approach", "pack_start", "group_start"),
            ("group_combat", "group_start", "group_end"),
            ("return_to_yard", "return_start", "return_end"),
        ]
    else:
        specs = []
    ranges = []
    for name, first, last in specs:
        if first not in markers or last not in markers:
            continue
        start = max(0, int(markers[first]) - offset)
        end = min(movie_frames, int(markers[last]) - offset)
        if end - start >= 4:
            ranges.append({"name": name, "start": start, "count": end - start})
    return ranges


def update_progress(container: str, character: str, mutate) -> dict:
    row = base.psql_json(container, (
        "SELECT json_build_object('progress', progress_state)::text FROM characters "
        f"WHERE name='{character}' LIMIT 1"
    ))
    base.require(row is not None, "character row missing while updating progress")
    progress = row["progress"]
    mutate(progress)
    payload = json.dumps(progress, ensure_ascii=False).replace("'", "''")
    base.psql(container, f"UPDATE characters SET progress_state = '{payload}'::jsonb WHERE name='{character}'")
    return progress


def inject_kit(progress: dict, weapon_instance: str, weapon_item: str) -> None:
    bag = progress.setdefault("bag", [])
    bag[:] = [item for item in bag if str(item.get("id", "")) not in ("wk.1", "wk.2")
              and not str(item.get("id", "")).startswith(("hp.", "gp."))]
    bag.append({"id": "wk.1", "item": "item.lost_moonspine", "count": 1, "affixes": [], "perfect": False,
                "locked": False, "new": False, "enhance": 0})
    bag.append({"id": "wk.2", "item": "item.glacier_greatsword", "count": 1, "affixes": [], "perfect": False,
                "locked": False, "new": False, "enhance": 0})
    bag.append({"id": "hp.1", "item": "item.health_potion", "count": 40, "affixes": [], "perfect": False,
                "locked": False, "new": False, "enhance": 0})
    bag.append({"id": "gp.1", "item": "item.greater_potion", "count": 20, "affixes": [], "perfect": False,
                "locked": False, "new": False, "enhance": 0})
    equipment = progress.setdefault("equipment", {})
    equipment["weapon"] = weapon_instance
    progress["equipped"] = weapon_instance
    appearance = progress.setdefault("appearance", {})
    appearance["weapon"] = weapon_item
    skills = progress.setdefault("skills", {})
    for skill_id in ("skill.slaughter_sword", "skill.battle_trance", "skill.half_moon", "skill.pierce_thrust",
                     "skill.fire_sword", "skill.wild_charge", "skill.sky_cleave", "skill.sun_chase",
                     "skill.flame_wheel", "skill.moon_cleave", "skill.iron_vow"):
        skills.setdefault(skill_id, 1)
    progress["quickbar"] = ["skill.flame_wheel", "skill.half_moon", "skill.pierce_thrust", "skill.battle_trance"]
    progress["toggles"] = {}
    progress["level"] = max(6, int(progress.get("level", 1)))
    progress["skill_points"] = max(4, int(progress.get("skill_points", 0)))


async def scenario(args, server, container: str, output: Path) -> dict:
    shots_dir = output / "shots"
    if shots_dir.exists():
        shutil.rmtree(shots_dir)
    shots_dir.mkdir(parents=True, exist_ok=True)
    suffix = uuid.uuid4().hex[:6]
    username = f"show_{suffix}"
    password = "nightfall1"
    character = f"展{suffix[:4]}"
    movie_root = output / "frames" if not args.no_movie else None
    runs: dict = {}
    timings: dict = {}

    def movie_dir(label: str) -> Path | None:
        return movie_root / label if movie_root is not None else None

    def phase_args(extra: list[str]) -> list[str]:
        return [
            f"--server-url=http://127.0.0.1:{server.port}",
            f"--username={username}",
            f"--password={password}",
            f"--character={character}",
            f"--dir={output}",
            f"--shots-dir={shots_dir}",
            *extra,
        ]

    wanted = {item.strip() for item in args.only.split(",") if item.strip()}

    def want(name: str) -> bool:
        return not wanted or name in wanted

    if want("solo"):
        started = time.monotonic()
        solo = await run_phase(args, "solo", phase_args(["--phase=solo"]), output, movie_dir("solo"), 260)
        runs["solo"] = solo
        timings["solo_s"] = round(time.monotonic() - started, 2)
        print(f"[showcase] solo PASS ({timings['solo_s']}s, avg {solo['notes'].get('avg_fps')} fps, "
              f"movie={solo['movie']})", flush=True)

    if want("weapons_light") or want("wilds") or want("weapons_heavy"):
        await server.stop()
        update_progress(container, character, lambda p: inject_kit(p, "wk.1", "item.lost_moonspine"))
        await server.start()

        if want("weapons_light"):
            started = time.monotonic()
            light = await run_phase(args, "weapons_light", phase_args(["--phase=weapons"]), output,
                                    movie_dir("weapons_light"), 200)
            runs["weapons_light"] = light
            timings["weapons_light_s"] = round(time.monotonic() - started, 2)
            print(f"[showcase] weapons_light PASS ({timings['weapons_light_s']}s, "
                  f"weapon={light['notes'].get('weapon_asset')}, movie={light['movie']})", flush=True)

        if want("wilds"):
            started = time.monotonic()
            wilds = await run_phase(args, "wilds", phase_args(["--phase=wilds"]), output, movie_dir("wilds"), 260)
            runs["wilds"] = wilds
            timings["wilds_s"] = round(time.monotonic() - started, 2)
            print(f"[showcase] wilds PASS ({timings['wilds_s']}s, group={wilds['notes'].get('group')}, "
                  f"movie={wilds['movie']})", flush=True)

    if want("weapons_heavy"):
        await server.stop()
        update_progress(container, character, lambda p: inject_kit(p, "wk.2", "item.glacier_greatsword"))
        await server.start()
        started = time.monotonic()
        heavy = await run_phase(args, "weapons_heavy", phase_args(["--phase=weapons"]), output,
                                movie_dir("weapons_heavy"), 200)
        runs["weapons_heavy"] = heavy
        timings["weapons_heavy_s"] = round(time.monotonic() - started, 2)
        print(f"[showcase] weapons_heavy PASS ({timings['weapons_heavy_s']}s, "
              f"weapon={heavy['notes'].get('weapon_asset')}, movie={heavy['movie']})", flush=True)

    clips: dict = {}
    if movie_root is not None:
        clips_dir = output / "clips"
        for label, run in runs.items():
            stats = run.get("movie", {})
            frames = int(stats.get("frames", 0))
            if frames <= 0:
                continue
            source = Path(stats.get("file", ""))
            fps = int(stats.get("fixed_fps", args.movie_fps or 10))
            width = int(stats.get("width", 0))
            height = int(stats.get("height", 0))
            phase_clips = []
            if args.full_videos:
                full = encode_clip(args, source, clips_dir / f"{label}.mp4", fps, width, height, 0, frames)
                if full is not None:
                    full["name"] = label
                    phase_clips.append(full)
            offset = 0
            process_frames = int(run["notes"].get("frames", frames))
            if process_frames > frames:
                offset = process_frames - frames
            for item in clip_ranges(run, frames, offset):
                encoded = encode_clip(args, source, clips_dir / f"{label}_{item['name']}.mp4", fps,
                                      width, height, item["start"], item["count"])
                if encoded is not None:
                    encoded["name"] = f"{label}_{item['name']}"
                    phase_clips.append(encoded)
            clips[label] = {"frame_offset": offset, "clips": phase_clips}
            print(f"[showcase] encoded {label}: {len(phase_clips)} clips (offset={offset})", flush=True)

    summary = {
        "character": character,
        "movie_fps": args.movie_fps if args.movie_fps > 0 else PHASE_FPS,
        "movie_size": args.movie_size,
        "runs": {name: {"notes": run["notes"], "renderer": run["renderer"], "movie": run.get("movie", {})}
                 for name, run in runs.items()},
        "clips": clips,
        "timings_s": timings,
    }
    (output / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return summary


async def run(args, output: Path, container: str, database_url: str) -> dict:
    server = base.ServerProcess(args, "server", output, database_url)
    try:
        await server.start()
        summary = await scenario(args, server, container, output)
        report = {"result": "pass", "summary": summary}
        (output / "result.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        return report
    finally:
        if server.proc is not None:
            await server.stop("SIGKILL")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--project", required=True)
    parser.add_argument("--server", required=True)
    parser.add_argument("--content", required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--movie-fps", type=int, default=0, help="override fixed FPS for every phase")
    parser.add_argument("--movie-size", default="960x540")
    parser.add_argument("--only", default="", help="comma-separated phase labels")
    parser.add_argument("--blender", default="blender")
    parser.add_argument("--full-videos", action="store_true", help="also encode whole-phase clips")
    parser.add_argument("--no-movie", action="store_true")
    args = parser.parse_args()
    args.godot = shutil.which(args.godot) or args.godot
    args.content = str(Path(args.content).resolve())
    args.output = args.output.resolve()
    args.output.mkdir(parents=True, exist_ok=True)
    args.godot_version = subprocess.run([args.godot, "--version"], text=True, capture_output=True).stdout.strip()
    image = os.environ.get("POSTGRES_IMAGE", "postgres:16")
    container = None
    try:
        container = base.docker(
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
        bindings = base.docker("port", container, "5432", capture=True).stdout.strip().splitlines()
        addresses = []
        for binding in bindings:
            host, port = binding.rsplit(":", 1)
            addresses.append((host.strip("[]"), int(port)))
        container_ip = base.docker(
            "inspect", "--format", "{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}",
            container, capture=True,
        ).stdout.strip()
        if container_ip:
            addresses.append((container_ip, 5432))
        address = next(((host, port) for host, port in addresses if base.reachable(host, port)), None)
        if address is None:
            raise RuntimeError("temporary PostgreSQL has no reachable TCP address")
        host, port = address
        database_url = f"postgres://postgres:phase1_test_only@{host}:{port}/postgres?sslmode=disable"
        report = asyncio.run(run(args, args.output, container, database_url))
        print(f"PASS warrior showcase: {args.output / 'result.json'}")
    except (OSError, RuntimeError, base.ScenarioError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        print(f"FAIL warrior showcase: {error}", file=sys.stderr)
        sys.exit(1)
    finally:
        if container is not None:
            subprocess.run(["docker", "stop", "--time", "2", container],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


if __name__ == "__main__":
    main()
