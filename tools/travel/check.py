"""
Map, navigation and travel end-to-end acceptance check against real Go,
PostgreSQL and Godot.

Flow:
1. Boot a temporary PostgreSQL 16 container and the compiled Go world server
   hosting every map including the new frostfall outpost.
2. Launch a second Godot client (--phase=peer) that enters the city and walks
   to a marker spot, then launch the shipped client (--phase=initial):
   minimap & big map layers/filters/POI details/pins/zoom/pan/coordinate
   keypad, teammate marker, wayfinder one-time travel kit, quartermaster
   supply kit salvage funding, fixed-point waypoint travel with cost and
   cooldown denials, cross-map portal auto-navigation with continuation,
   visit-unlocked wilds waypoint, manual interruption, stop navigation,
   unreachable & level-gate feedback, and captures screenshots plus frame,
   draw-call and memory metrics.
3. Stop the server gracefully, assert PostgreSQL progress JSONB, settlement
   audits and checkpoint maps, then apply the level-26 fixture used for the
   high-level travel scenarios and restart the server.
4. Launch the client again (--phase=resume, --expect-map=map.embermoon_wilds):
   combat-lock travel denial, random scroll travel from the bag outside the
   safe zone, safe-zone denial, town return via return scroll, multi-hop
   cross-map navigation city -> bonecrypt_1 -> bonecrypt_2, boss-arena
   no-teleport denial, cross-continent waypoint travel to frostfall outpost,
   outpost portal auto-navigation back to the city and a final cross-continent
   travel back to the outpost, plus screenshots and metrics.
5. Stop the server, assert final persisted state (outpost bind, waypoints,
   gold, scrolls, travel cooldown timestamp, audits), restart and run a
   low-quality pass (--phase=low --quality=low) capturing screenshots.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import platform
import re
import shutil
import socket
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
    "00_city_minimap_peer", "01_map_city", "02_map_city_teammate",
    "03_map_city_npc_details", "04_map_continent_embermoon", "05_map_world",
    "06_map_outpost_preview", "07_map_outpost_waypoint_locked",
    "08_map_keypad_invalid", "09_map_cursor_keypad", "10_map_pin",
    "11_minimap_nav_route", "12_wayfinder_kit_dialogue",
    "13_map_waypoint_selected", "14_city_waypoint_arrived",
    "15_map_cooldown_denial", "16_map_portal_details",
    "17_minimap_crossmap_arrow", "18_map_crossmap_route",
    "19_wilds_waypoint_unlocked", "20_map_nav_route_stop",
    "21_wilds_unreachable_feedback", "22_map_level_gate_toast",
    "23_wilds_initial_final",
]
RESUME_SHOTS = [
    "20_resumed_wilds_minimap", "21_map_wilds_monster_selected",
    "22_map_combat_lock_toast", "23_wilds_safezone_denial",
    "24_wilds_outside_camp", "25_bag_random_scroll_selected",
    "26_wilds_random_landed", "27_map_wilds_after_random",
    "28_wilds_random_safe_wait", "29_city_town_return_arrived",
    "30_minimap_multihop_arrow", "31_bonecrypt2_arrived",
    "32_map_boss_arena_no_teleport", "33_map_outpost_waypoint",
    "34_outpost_arrived", "35_map_outpost_current",
    "36_map_outpost_portal_details", "37_city_via_outpost_portal",
    "38_outpost_final",
]
LOW_SHOTS = ["40_low_outpost_map", "41_low_continent", "42_low_world", "43_low_outpost_world"]


class ScenarioError(RuntimeError):
    pass


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ScenarioError(message)


def docker(*args, capture=False):
    return subprocess.run(["docker", *args], check=True, text=True, capture_output=capture)


def reachable(host: str, port: int) -> bool:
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


async def start_godot(args, label: str, output: Path, extra: list[str], script: str):
    env = client_env(output, label)
    log_path = output / f"{label}.log"
    result_path = output / f"{label}.json"
    log = log_path.open("w", encoding="utf-8")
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
    return proc, log, log_path, result_path


async def finish_godot(label: str, proc, log, log_path: Path, result_path: Path, timeout: float) -> dict:
    try:
        code = await asyncio.wait_for(proc.wait(), timeout=timeout)
    except asyncio.TimeoutError:
        proc.kill()
        await proc.wait()
        log.close()
        raise ScenarioError(f"{label}: Godot timed out after {timeout}s\n{(await read_text(log_path))[-3000:]}")
    log.close()
    log_text = await read_text(log_path)
    require(code == 0, f"{label}: Godot exited {code}\n{log_text[-3000:]}")
    require(not ERROR_RE.search(log_text), f"{label}: Godot log contains errors\n{log_text[-3000:]}")
    require(result_path.is_file(), f"{label}: missing result receipt")
    result = json.loads(result_path.read_text(encoding="utf-8"))
    require(result.get("result") == "pass" and not result.get("errors"),
            f"{label}: result failed: {result.get('errors')}")
    return result


async def run_godot(args, label: str, output: Path, extra: list[str], script: str, timeout: float) -> dict:
    proc, log, log_path, result_path = await start_godot(args, label, output, extra, script)
    return await finish_godot(label, proc, log, log_path, result_path, timeout)


def check_shots(shots_dir: Path, names: list[str], label: str) -> None:
    for name in names:
        image = shots_dir / f"{name}.png"
        require(image.is_file() and image.stat().st_size > 4096,
                f"{label} screenshot missing/tiny: {name}")


def find_reason(events: list, kind: str, reason: str) -> dict:
    for event in events:
        if event.get("kind") == kind and event.get("reason") == reason:
            return event
    return {}


def bag_stock(progress: dict, item_id: str) -> int:
    total = 0
    for entry in progress.get("bag", []):
        if entry.get("item") == item_id:
            total += max(1, int(entry.get("count", 0)))
    return total


async def scenario(args, server: ServerProcess, container: str, output: Path) -> dict:
    shots_dir = output / "shots"
    low_shots_dir = output / "shots-low"
    initial_dir = output / "initial"
    resume_dir = output / "resume"
    low_dir = output / "low"
    peer_dir = output / "peer"
    peer_shots = peer_dir / "shots"
    for directory in [shots_dir, low_shots_dir, initial_dir, resume_dir, low_dir, peer_dir, peer_shots]:
        if directory.exists():
            shutil.rmtree(directory)
        directory.mkdir(parents=True, exist_ok=True)
    suffix = uuid.uuid4().hex[:6]
    base_url = f"http://127.0.0.1:{server.port}"
    username = f"travel_{suffix}"
    password = "nightfall1"
    character = f"行旅{suffix[:4]}"
    peer_user = f"travelpeer_{suffix}"
    peer_character = f"同行{suffix[:4]}"
    common_args = [
        f"--server-url={base_url}",
        f"--username={username}",
        f"--password={password}",
        f"--character={character}",
    ]
    peer_stop = peer_dir / "peer.stop"
    peer_args = [
        f"--server-url={base_url}",
        f"--username={peer_user}",
        f"--password={password}",
        f"--character={peer_character}",
        f"--dir={peer_dir}",
        f"--shots-dir={peer_shots}",
        "--phase=peer",
        f"--stop-file={peer_stop}",
    ]
    peer_ready = peer_dir / "peer_ready.json"

    t0 = time.monotonic()
    peer_proc, peer_log, peer_log_path, peer_result_path = await start_godot(
        args, "client-peer", output, peer_args, "res://tests/travel_smoke.gd")
    deadline = time.monotonic() + 35
    while time.monotonic() < deadline:
        if peer_ready.is_file():
            break
        if peer_proc.returncode is not None:
            peer_log.close()
            raise ScenarioError(
                f"client-peer exited early {peer_proc.returncode}\n{(await read_text(peer_log_path))[-3000:]}")
        await asyncio.sleep(0.1)
    else:
        peer_log.close()
        raise ScenarioError(f"client-peer did not become ready\n{(await read_text(peer_log_path))[-3000:]}")
    peer_ready_data = json.loads(peer_ready.read_text(encoding="utf-8"))
    require(peer_ready_data.get("character") == peer_character,
            f"peer ready payload mismatch: {peer_ready_data}")
    print("[travel] peer online", flush=True)

    initial_extra = common_args + [
        f"--dir={initial_dir}",
        f"--shots-dir={shots_dir}",
        "--phase=initial",
    ]
    initial_result = await run_godot(args, "client-initial", output, initial_extra,
                                     "res://tests/travel_smoke.gd", 360)
    peer_stop.write_text("stop\n", encoding="utf-8")
    peer_result = await finish_godot("client-peer", peer_proc, peer_log, peer_log_path, peer_result_path, 20)
    peer_notes = peer_result.get("notes", {}).get("peer", {})
    require(peer_notes.get("arrived") is True, f"peer navigation did not arrive: {peer_notes}")
    check_shots(shots_dir, INITIAL_SHOTS, "initial")
    check_shots(peer_shots, ["peer_hold"], "peer")

    initial_notes = initial_result.get("notes", {})
    initial = initial_notes.get("initial", {})
    fresh = initial.get("fresh", {})
    require(int(fresh.get("level", 0)) == 1 and int(fresh.get("gold", -1)) == 0,
            f"initial fresh state mismatch: {fresh}")
    require(fresh.get("waypoints") == ["waypoint.embermoon_city"],
            f"initial waypoints mismatch: {fresh.get('waypoints')}")
    require(fresh.get("town_bind") == "map.embermoon_city", f"initial town bind mismatch: {fresh}")
    require(int(fresh.get("remotes", 0)) >= 1, f"peer remote not visible on initial: {fresh}")
    require(initial.get("teammate_selected") is True, "teammate marker selection evidence missing")
    kit = initial.get("kit", {})
    require(int(kit.get("return_scrolls", 0)) == 2 and int(kit.get("random_scrolls", 0)) == 2
            and kit.get("done_talk") is True,
            f"wayfinder kit evidence mismatch: {kit}")
    salvage = initial.get("salvage", {})
    require(int(salvage.get("count", 0)) == 9 and int(salvage.get("gold", 0)) == 144,
            f"salvage funding mismatch: {salvage}")
    wayfinder_nav = initial.get("wayfinder_nav", {})
    wf_pos = wayfinder_nav.get("pos", [])
    require(len(wf_pos) == 2 and abs(wf_pos[0]) <= 0.9 and abs(wf_pos[1] - 38.0) <= 0.9,
            f"wayfinder coordinate navigation evidence mismatch: {wayfinder_nav}")
    wp_travel = initial.get("waypoint_travel", {})
    require(wp_travel.get("event", {}).get("reason") == "waypoint"
            and int(wp_travel.get("event", {}).get("gold", 0)) == 20
            and wp_travel.get("event", {}).get("waypoint") == "waypoint.embermoon_city",
            f"waypoint travel event mismatch: {wp_travel}")
    wp_pos = wp_travel.get("pos", [])
    require(len(wp_pos) == 2 and abs(wp_pos[0] + 14.0) <= 1.0 and abs(wp_pos[1] - 14.0) <= 1.0,
            f"waypoint travel position mismatch: {wp_travel}")
    require(int(wp_travel.get("gold_before", 0)) == 144 and int(wp_travel.get("gold_after", 0)) == 124,
            f"waypoint travel gold mismatch: {wp_travel}")
    require(int(wp_travel.get("cooldown_ticks", 0)) > 0, f"waypoint travel cooldown missing: {wp_travel}")
    denials = initial.get("denials", {})
    require("无法使用" in str(denials.get("city_random_toast", "")) or "此处无法" in str(denials.get("city_random_toast", "")),
            f"city random travel toast mismatch: {denials.get('city_random_toast')}")
    require(bool(denials.get("locked_waypoint_toast")), "locked waypoint toast missing")
    require("冷却" in str(denials.get("cooldown_toast", ""))
            and denials.get("cooldown_event", {}).get("reason") == "travel_cooldown",
            f"cooldown denial evidence mismatch: {denials}")
    require(denials.get("unreachable_event", {}).get("reason") == "unreachable"
            and denials.get("unreachable_float") is True,
            f"unreachable feedback mismatch: {denials}")
    require("等级不足" in str(denials.get("level_panel_toast", ""))
            and "等级不足" in str(denials.get("level_disabled_text", ""))
            and denials.get("level_denial_event", {}).get("reason") == "level_too_low",
            f"level gate denial evidence mismatch: {denials}")
    cross = initial.get("cross_map", {})
    nav_path = cross.get("nav_path", {})
    hops = nav_path.get("route", [])
    require(nav_path.get("target_map") == "map.embermoon_wilds" and len(hops) >= 1
            and hops[0].get("portal") == "portal.city_to_wild",
            f"cross-map route evidence mismatch: {nav_path}")
    require(cross.get("started", {}).get("reason") == "started"
            and cross.get("arrived", {}).get("reason") == "arrived"
            and cross.get("waypoint_event", {}).get("waypoint") == "waypoint.embermoon_wilds"
            and cross.get("waypoint_event", {}).get("reason") == "unlocked",
            f"cross-map navigation events mismatch: {cross}")
    require(cross.get("map_id") == "map.embermoon_wilds"
            and cross.get("waypoints") == ["waypoint.embermoon_city", "waypoint.embermoon_wilds"]
            and cross.get("town_bind") == "map.embermoon_city"
            and int(cross.get("gold", 0)) == 124
            and int(cross.get("return_scrolls", 0)) == 2 and int(cross.get("random_scrolls", 0)) == 2,
            f"cross-map arrival state mismatch: {cross}")
    wild_pos = cross.get("pos", [])
    require(len(wild_pos) == 2 and abs(wild_pos[0] + 52.0) <= 1.0 and abs(wild_pos[1] - 5.0) <= 1.0,
            f"cross-map arrival position mismatch: {wild_pos}")
    manual = initial.get("manual_interrupt", {})
    require(manual.get("event", {}).get("reason") == "manual" and manual.get("cleared") is True
            and manual.get("started", {}).get("reason") == "started",
            f"manual interruption evidence mismatch: {manual}")
    stop_nav = initial.get("stop_nav", {})
    require(stop_nav.get("event", {}).get("reason") == "cancelled" and stop_nav.get("cleared") is True
            and stop_nav.get("started", {}).get("reason") == "started",
            f"stop navigation evidence mismatch: {stop_nav}")
    audio = initial.get("audio", {})
    for clip in ["map_open", "map_close", "map_tab", "map_pin", "nav_start", "nav_arrive", "nav_cancel",
                 "travel_cast", "travel_arrive", "waypoint_unlock"]:
        require(audio.get(clip) is True, f"initial audio clip missing: {clip} {audio}")
    frames = initial.get("frames", {})
    require(int(frames.get("count", 0)) > 0 and int(frames.get("peak_draw_calls", 0)) > 0,
            f"initial frame metrics missing: {frames}")
    renderer = initial_result.get("renderer", {})
    require(renderer.get("method") == "gl_compatibility", f"unexpected renderer: {renderer}")
    final_pos = initial.get("final_pos", [])
    require(len(final_pos) == 2 and abs(final_pos[0] + 52.0) <= 1.2 and abs(final_pos[1] - 5.0) <= 1.2,
            f"initial final position mismatch: {final_pos}")
    print(f"[travel] initial phase PASS ({time.monotonic() - t0:.1f}s, "
          f"p95 {frames.get('p95_ms')}ms, peak {frames.get('peak_draw_calls')} draw calls)", flush=True)

    # Graceful shutdown persists progress; inspect PostgreSQL JSONB + audits.
    server_peak_rss = read_peak_rss(server.proc.pid) if server.proc is not None else 0
    exit_code = await server.stop()
    require(exit_code == 0 and "world shutdown completed" in await server.logs(),
            "server did not shut down cleanly after initial run")
    row = psql_json(container, (
        "SELECT json_build_object('character_id', character_id, 'map_id', map_id, "
        "'x', position_x, 'z', position_z, 'progress', progress_state)::text FROM characters "
        f"WHERE name='{character}' LIMIT 1"
    ))
    require(row is not None, "character row missing after initial shutdown")
    character_id = row["character_id"]
    progress = row["progress"]
    require(row["map_id"] == "map.embermoon_wilds", f"persisted map mismatch: {row['map_id']}")
    require(abs(float(row["x"]) + 52.0) <= 1.5 and abs(float(row["z"]) - 5.0) <= 1.5,
            f"persisted wilds position mismatch: {row['x']},{row['z']}")
    require(int(progress.get("level", 0)) == 1 and int(progress.get("xp", -1)) == 0,
            f"persisted level/xp mismatch: {progress.get('level')} {progress.get('xp')}")
    require(progress.get("waypoints") == ["waypoint.embermoon_city", "waypoint.embermoon_wilds"],
            f"persisted waypoints mismatch: {progress.get('waypoints')}")
    require(progress.get("town_bind") == "map.embermoon_city",
            f"persisted town bind mismatch: {progress.get('town_bind')}")
    require(progress.get("travel_kit_claimed") is True, "travel_kit_claimed not persisted")
    require(int(progress.get("travel_ready_at_ms", 0)) > 0, "travel_ready_at_ms not persisted")
    require(int(progress.get("currencies", {}).get("gold", 0)) == 124,
            f"persisted gold mismatch: {progress.get('currencies')}")
    require(bag_stock(progress, "item.return_scroll") == 2 and bag_stock(progress, "item.random_scroll") == 2,
            "persisted wayfinder scrolls mismatch")
    require(bag_stock(progress, "item.night_tome") == 1, "persisted night tome missing")
    audits = psql_json(container, (
        "SELECT coalesce(json_agg(json_build_object('kind', kind, 'target_id', target_id, "
        "'detail', detail) ORDER BY created_at), '[]'::json)::text FROM settlement_audit "
        f"WHERE subject_id='{character_id}'"
    ))
    travel_audits = [item for item in audits if item["kind"] == "travel"]
    transfer_audits = [item for item in audits if item["kind"] == "transfer"]
    require(any(item["detail"].get("mode") == "waypoint"
                and item["detail"].get("waypoint") == "waypoint.embermoon_city"
                and int(item["detail"].get("gold", 0)) == 20
                and item["detail"].get("from_map") == "map.embermoon_city"
                for item in travel_audits),
            f"waypoint travel audit missing: {travel_audits}")
    require(any(item["detail"].get("portal") == "portal.city_to_wild"
                and item["target_id"] == "map.embermoon_wilds" for item in transfer_audits),
            f"city_to_wild transfer audit missing: {transfer_audits}")
    checkpoints = psql(container, (
        f"SELECT coalesce(string_agg(DISTINCT map_id, ','), '') FROM position_checkpoints "
        f"WHERE character_id='{character_id}'"
    ))
    require("map.embermoon_city" in checkpoints and "map.embermoon_wilds" in checkpoints,
            f"initial checkpoint maps mismatch: {checkpoints}")
    print("[travel] initial PostgreSQL persistence & audits PASS", flush=True)

    # Fixture: raise the character to max level for cross-continent, multi-hop
    # and boss-arena scenarios while keeping every persisted travel field.
    psql(container, (
        "UPDATE characters SET progress_state = "
        "jsonb_set(jsonb_set(progress_state, '{level}', '26'::jsonb), '{xp}', '0'::jsonb) "
        f"WHERE character_id='{character_id}'"
    ))
    restarted_port = await server.start()
    require(restarted_port == server.port, "restarted server moved ports")
    await asyncio.sleep(0.2)

    resume_extra = common_args + [
        f"--dir={resume_dir}",
        f"--shots-dir={shots_dir}",
        "--phase=resume",
        "--expect-map=map.embermoon_wilds",
    ]
    t1 = time.monotonic()
    resume_result = await run_godot(args, "client-resume", output, resume_extra,
                                    "res://tests/travel_smoke.gd", 420)
    check_shots(shots_dir, RESUME_SHOTS, "resume")
    resume = resume_result.get("notes", {}).get("resume", {})
    restored = resume.get("restored", {})
    require(int(restored.get("level", 0)) == 26 and restored.get("map_id") == "map.embermoon_wilds"
            and restored.get("town_bind") == "map.embermoon_city"
            and int(restored.get("gold", 0)) == 124
            and int(restored.get("return_scrolls", 0)) == 2 and int(restored.get("random_scrolls", 0)) == 2,
            f"resume restored state mismatch: {restored}")
    rpos = restored.get("pos", [])
    require(len(rpos) == 2 and abs(rpos[0] + 52.0) <= 2.0 and abs(rpos[1] - 5.0) <= 2.0,
            f"resume restored position mismatch: {rpos}")
    require(set(restored.get("waypoints", [])) == {
        "waypoint.embermoon_city", "waypoint.embermoon_wilds", "waypoint.frostfall_outpost"},
        f"resume waypoints mismatch: {restored.get('waypoints')}")
    combat = resume.get("combat_lock", {})
    require(combat.get("hurt_received") is True and "战斗" in str(combat.get("panel_toast", ""))
            and combat.get("server_denial", {}).get("reason") == "in_combat"
            and combat.get("escaped") is True,
            f"combat lock evidence mismatch: {combat}")
    random = resume.get("random", {})
    require(random.get("use_event", {}).get("item") == "item.random_scroll"
            and random.get("travel_event", {}).get("reason") == "random"
            and float(random.get("moved_m", 0.0)) >= 17.2
            and int(random.get("cooldown_ticks", 0)) > 0
            and int(random.get("gold", 0)) == 124 and int(random.get("random_scrolls", 0)) == 1
            and int(random.get("safe_wait_hurt", -1)) == 0,
            f"random scroll travel evidence mismatch: {random}")
    safe = resume.get("safe_zone_denial", {})
    require(safe.get("event", {}).get("reason") == "forbid_safe_zone" and safe.get("float_shown") is True,
            f"safe-zone denial evidence mismatch: {safe}")
    town = resume.get("town_return", {})
    tpos = town.get("pos", [])
    require(len(tpos) == 2 and abs(tpos[0]) <= 1.1 and abs(tpos[1] - 16.0) <= 1.1
            and int(town.get("return_scrolls", -1)) == 1 and int(town.get("gold", 0)) == 124,
            f"town return evidence mismatch: {town}")
    require(any("抵达" in text or "传送" in text for text in town.get("banners", [])),
            f"town return banner missing: {town.get('banners')}")
    multihop = resume.get("multihop", {})
    multi_hops = multihop.get("hops", [])
    require(multihop.get("nav_path", {}).get("target_map") == "map.bonecrypt_2" and len(multi_hops) == 2
            and multihop.get("event", {}).get("reason") == "arrived",
            f"multi-hop evidence mismatch: {multihop}")
    mpos = multihop.get("pos", [])
    require(len(mpos) == 2 and abs(mpos[0] + 34.0) <= 1.3 and abs(mpos[1]) <= 1.3,
            f"multi-hop arrival position mismatch: {mpos}")
    no_tp = resume.get("no_teleport", {})
    require("禁传" in str(no_tp.get("panel_toast", ""))
            and no_tp.get("server_denial", {}).get("reason") == "no_teleport_zone",
            f"no-teleport evidence mismatch: {no_tp}")
    outpost = resume.get("outpost_travel", {})
    require("跨大陆" in str(outpost.get("lines", ""))
            and int(outpost.get("gold_before", 0)) == 124 and int(outpost.get("gold_after", 0)) == 79
            and outpost.get("town_bind") == "map.frostfall_outpost",
            f"outpost waypoint evidence mismatch: {outpost}")
    require(any("抵达" in text or "传送" in text for text in outpost.get("banners", [])),
            f"outpost arrival banner missing: {outpost.get('banners')}")
    portal_return = resume.get("outpost_portal_return", {})
    ppos = portal_return.get("pos", [])
    require(portal_return.get("started", {}).get("reason") == "started"
            and portal_return.get("arrived", {}).get("reason") == "arrived"
            and len(ppos) == 2 and abs(ppos[0] + 14.0) <= 1.2 and abs(ppos[1] - 14.0) <= 1.2,
            f"outpost portal return evidence mismatch: {portal_return}")
    final = resume.get("final", {})
    fpos = final.get("pos", [])
    require(final.get("map_id") == "map.frostfall_outpost"
            and len(fpos) == 2 and abs(fpos[0] + 10.0) <= 1.2 and abs(fpos[1] - 4.0) <= 1.2
            and int(final.get("gold", 0)) == 34 and final.get("town_bind") == "map.frostfall_outpost"
            and int(final.get("travel_cd", 0)) > 0
            and int(final.get("return_scrolls", -1)) == 1 and int(final.get("random_scrolls", -1)) == 1,
            f"resume final state mismatch: {final}")
    require(set(final.get("waypoints", [])) == {
        "waypoint.embermoon_city", "waypoint.embermoon_wilds", "waypoint.frostfall_outpost",
        "waypoint.bonecrypt"},
        f"resume final waypoints mismatch: {final.get('waypoints')}")
    raudio = resume.get("audio", {})
    for clip in ["map_open", "map_close", "map_tab", "travel_cast", "travel_arrive", "waypoint_unlock",
                 "nav_start", "nav_arrive"]:
        require(raudio.get(clip) is True, f"resume audio clip missing: {clip} {raudio}")
    rframes = resume.get("frames", {})
    require(int(rframes.get("count", 0)) > 0 and int(rframes.get("peak_draw_calls", 0)) > 0,
            f"resume frame metrics missing: {rframes}")
    print(f"[travel] resume phase PASS ({time.monotonic() - t1:.1f}s, "
          f"p95 {rframes.get('p95_ms')}ms, peak {rframes.get('peak_draw_calls')} draw calls)", flush=True)

    exit_code = await server.stop()
    require(exit_code == 0 and "world shutdown completed" in await server.logs(),
            "server did not shut down cleanly after resume run")
    row2 = psql_json(container, (
        "SELECT json_build_object('map_id', map_id, 'x', position_x, 'z', position_z, "
        "'progress', progress_state)::text FROM characters "
        f"WHERE character_id='{character_id}' LIMIT 1"
    ))
    require(row2 is not None, "character row missing after resume shutdown")
    progress2 = row2["progress"]
    require(row2["map_id"] == "map.frostfall_outpost"
            and abs(float(row2["x"]) + 10.0) <= 1.5 and abs(float(row2["z"]) - 4.0) <= 1.5,
            f"persisted final position/map mismatch: {row2['map_id']} {row2['x']},{row2['z']}")
    require(int(progress2.get("level", 0)) == 26 and int(progress2.get("xp", -1)) == 0,
            f"persisted final level mismatch: {progress2.get('level')} {progress2.get('xp')}")
    require(progress2.get("town_bind") == "map.frostfall_outpost",
            f"persisted outpost town bind mismatch: {progress2.get('town_bind')}")
    require(set(progress2.get("waypoints", [])) == {
        "waypoint.embermoon_city", "waypoint.embermoon_wilds", "waypoint.frostfall_outpost",
        "waypoint.bonecrypt"},
        f"persisted final waypoints mismatch: {progress2.get('waypoints')}")
    require(int(progress2.get("currencies", {}).get("gold", 0)) == 34,
            f"persisted final gold mismatch: {progress2.get('currencies')}")
    require(bag_stock(progress2, "item.return_scroll") == 1
            and bag_stock(progress2, "item.random_scroll") == 1,
            "persisted final scroll counts mismatch")
    require(progress2.get("travel_kit_claimed") is True, "travel_kit_claimed lost after restart")
    require(int(progress2.get("travel_ready_at_ms", 0)) > 0, "travel cooldown timestamp not persisted")
    audits2 = psql_json(container, (
        "SELECT coalesce(json_agg(json_build_object('kind', kind, 'target_id', target_id, "
        "'detail', detail) ORDER BY created_at), '[]'::json)::text FROM settlement_audit "
        f"WHERE subject_id='{character_id}'"
    ))
    travel_audits2 = [item for item in audits2 if item["kind"] == "travel"]
    transfer_audits2 = [item for item in audits2 if item["kind"] == "transfer"]
    require(any(item["detail"].get("mode") == "random" and item["detail"].get("map") == "map.embermoon_wilds"
                for item in travel_audits2), f"random travel audit missing: {travel_audits2}")
    require(any(item["detail"].get("mode") == "town" and item["target_id"] == "map.embermoon_city"
                for item in transfer_audits2), f"town return transfer audit missing: {transfer_audits2}")
    require(any(item["detail"].get("mode") == "waypoint" and item["target_id"] == "map.frostfall_outpost"
                for item in transfer_audits2), f"outpost waypoint transfer audit missing: {transfer_audits2}")
    require(any(item["detail"].get("portal") == "portal.outpost_to_city" for item in transfer_audits2),
            f"outpost portal transfer audit missing: {transfer_audits2}")
    require(any(item["detail"].get("portal") == "portal.city_to_wild" for item in transfer_audits2),
            f"city portal transfer audit missing: {transfer_audits2}")
    checkpoints2 = psql(container, (
        f"SELECT coalesce(string_agg(DISTINCT map_id, ','), '') FROM position_checkpoints "
        f"WHERE character_id='{character_id}'"
    ))
    for map_id in ["map.embermoon_city", "map.embermoon_wilds", "map.bonecrypt_1", "map.bonecrypt_2", "map.bonecrypt_3", "map.bonecrypt_4",
                   "map.frostfall_outpost"]:
        require(map_id in checkpoints2, f"checkpoint map missing {map_id}: {checkpoints2}")
    print("[travel] resume PostgreSQL persistence & audits PASS", flush=True)

    restarted_port = await server.start()
    require(restarted_port == server.port, "restarted server moved ports on low pass")
    await asyncio.sleep(0.2)
    low_extra = common_args + [
        f"--dir={low_dir}",
        f"--shots-dir={low_shots_dir}",
        "--phase=low",
        "--expect-map=map.frostfall_outpost",
        "--quality=low",
    ]
    low_result = await run_godot(args, "client-low", output, low_extra,
                                 "res://tests/travel_smoke.gd", 150)
    check_shots(low_shots_dir, LOW_SHOTS, "low")
    low = low_result.get("notes", {}).get("low", {})
    low_restored = low.get("restored", {})
    require(low_restored.get("map_id") == "map.frostfall_outpost"
            and low_restored.get("town_bind") == "map.frostfall_outpost"
            and int(low_restored.get("gold", 0)) == 34
            and int(low_restored.get("return_scrolls", 0)) == 1
            and int(low_restored.get("random_scrolls", 0)) == 1,
            f"low-quality restored state mismatch: {low_restored}")
    low_frames = low.get("frames", {})
    require(int(low_frames.get("count", 0)) > 0 and int(low_frames.get("peak_draw_calls", 0)) > 0,
            f"low-quality frame metrics missing: {low_frames}")
    print("[travel] low-quality pass PASS", flush=True)

    logs = await server.logs()
    require("panic:" not in logs and "fatal error:" not in logs, "server log contains a panic")
    server_peak_rss = max(server_peak_rss, read_peak_rss(server.proc.pid) if server.proc is not None else 0)
    exit_code = await server.stop()
    require(exit_code == 0 and "world shutdown completed" in await server.logs(),
            "server did not shut down cleanly at the end")

    summary = {
        "result": "pass",
        "shots": {
            "standard": [str(shots_dir / f"{name}.png") for name in INITIAL_SHOTS + RESUME_SHOTS],
            "low": [str(low_shots_dir / f"{name}.png") for name in LOW_SHOTS],
            "peer": [str(peer_shots / "peer_hold.png")],
        },
        "peer": peer_notes,
        "initial": {
            "fresh": fresh,
            "kit": kit,
            "salvage": salvage,
            "waypoint_travel": wp_travel,
            "denials": denials,
            "cross_map": cross,
            "manual_interrupt": manual,
            "stop_nav": stop_nav,
            "audio": audio,
            "frames": frames,
            "draw_calls_by_shot": initial_notes.get("draw_calls_by_shot"),
            "renderer": initial.get("renderer"),
        },
        "resume": {
            "restored": restored,
            "combat_lock": combat,
            "random": random,
            "safe_zone_denial": safe,
            "town_return": town,
            "multihop": multihop,
            "no_teleport": no_tp,
            "outpost_travel": outpost,
            "outpost_portal_return": portal_return,
            "final": final,
            "audio": raudio,
            "frames": rframes,
            "draw_calls_by_shot": resume_result.get("notes", {}).get("draw_calls_by_shot"),
            "renderer": resume.get("renderer"),
        },
        "low": {
            "restored": low_restored,
            "frames": low_frames,
            "renderer": low.get("renderer"),
        },
        "persisted": {
            "character_id": character_id,
            "initial": {
                "map_id": row["map_id"], "x": row["x"], "z": row["z"],
                "level": progress.get("level"), "xp": progress.get("xp"),
                "gold": progress.get("currencies", {}).get("gold"),
                "waypoints": progress.get("waypoints"), "town_bind": progress.get("town_bind"),
                "travel_kit_claimed": progress.get("travel_kit_claimed"),
                "travel_ready_at_ms": progress.get("travel_ready_at_ms"),
                "audits": audits,
            },
            "final": {
                "map_id": row2["map_id"], "x": row2["x"], "z": row2["z"],
                "level": progress2.get("level"), "xp": progress2.get("xp"),
                "gold": progress2.get("currencies", {}).get("gold"),
                "waypoints": progress2.get("waypoints"), "town_bind": progress2.get("town_bind"),
                "travel_kit_claimed": progress2.get("travel_kit_claimed"),
                "travel_ready_at_ms": progress2.get("travel_ready_at_ms"),
                "audits": audits2,
            },
            "checkpoint_maps": checkpoints2,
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
            "server_peak_rss_kb": server_peak_rss,
        },
    }
    (output / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return summary


def read_peak_rss(pid: int) -> int:
    try:
        for line in Path(f"/proc/{pid}/status").read_text().splitlines():
            if line.startswith("VmHWM:"):
                return int(line.split()[1])
    except OSError:
        pass
    return 0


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
        print(f"PASS travel check: {args.output / 'result.json'} ({report['seconds']}s)")
        return report
    except (OSError, RuntimeError, ScenarioError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        print(f"FAIL travel check: {error}", file=sys.stderr)
        sys.exit(1)
    finally:
        if container is not None:
            subprocess.run(["docker", "stop", "--time", "2", container],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


if __name__ == "__main__":
    main()
