"""
Warrior battlefield acceptance: real PostgreSQL 16 + Go world + two Godot
clients covering a field BOSS party fight and multiplayer PvP.

Flow:
1. Boot a temporary PostgreSQL 16 container and the compiled Go server hosting
   all Embermoon maps.
2. Register fixtures through the HTTP API (verifying male/female body
   selection and invalid-body denial), seed realistic Lv5 progress with all
   warrior skills, then run a scout client to checkpoint the shared map state
   and locate the roaming ash-hound alpha BOSS home.
3. Launch two live rendered clients (male `asset.waywatcher` + female
   `asset.waywatcher_female`) at the BOSS fixture. Both confirm their rigs and
   the peer's rig from real snapshots, capture the BOSS telegraph, interrupt
   its windup with 野蛮冲撞 (stun 20 ticks), then burst through enrage and death
   while capturing both perspectives and feel metrics.
4. Launch a second male/female pair in the wilds corridor outside the safe
   zone: toggle 纷争 mode, land an open-PK hit, accept a duel, fight to duel
   death, verify settlement, respawn timing and the revive clip.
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
import uuid
from datetime import datetime, timezone
from pathlib import Path

ERROR_RE = re.compile(r"SCRIPT ERROR|^ERROR:|^Parse Error:|SHADER ERROR", re.MULTILINE)
PORT_RE = re.compile(r"listening on 127\.0\.0\.1:(\d+)")
MAP_IDS = [
    "map.embermoon_city", "map.embermoon_wilds", "map.bonecrypt_1", "map.bonecrypt_2", "map.bonecrypt_3", "map.bonecrypt_4",
    "map.drowned_mire_1", "map.drowned_mire_2", "map.drowned_mire_3", "map.drowned_mire_4", "map.cinder_forge_1",
    "map.cinder_forge_2", "map.cinder_forge_3", "map.cinder_forge_4", "map.frostcrow_keep_1", "map.frostcrow_keep_2",
    "map.frostcrow_keep_3", "map.frostcrow_keep_4", "map.abyssal_moonwell_1", "map.abyssal_moonwell_2",
    "map.abyssal_moonwell_3", "map.abyssal_moonwell_4",
    "map.frostfall_outpost",
]
ASH_FIXTURES = {
    "-18,-24": (-15.47, -20.4),
    "-13,-31": (-13.69, -27.06),
    "-26,-18": (-23.47, -14.4),
}
BOSS_SHOTS = ["boss_start", "boss_telegraph", "boss_interrupt", "boss_enrage", "boss_death"]
PVP_A_SHOTS = ["pvp_start", "pvp_pk", "pvp_free_hit", "pvp_duel_start", "pvp_hit", "pvp_duel_finished"]
PVP_B_SHOTS = ["pvp_start", "pvp_pk", "pvp_free_hit", "pvp_duel_start", "pvp_death", "pvp_respawn"]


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
        self.log_path = output / f"{label}.log"
        self.proc: asyncio.subprocess.Process | None = None
        self.log_file = None

    async def start(self) -> int:
        env = os.environ.copy()
        env["DATABASE_URL"] = self.database_url
        self.log_file = self.log_path.open("w", encoding="utf-8")
        self.proc = await asyncio.create_subprocess_exec(
            self.args.server, "-addr", f"127.0.0.1:{self.port}", "-content", self.args.content,
            "-map", "map.embermoon_city", "-maps", ",".join(MAP_IDS), "-instances", "1",
            "-realm-name", "余烬月城", stdout=self.log_file, stderr=asyncio.subprocess.STDOUT, env=env,
        )
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline:
            if self.proc.returncode is not None:
                raise ScenarioError(f"server exited early with {self.proc.returncode}")
            text = await read_text(self.log_path)
            match = PORT_RE.search(text)
            if match:
                self.port = int(match.group(1))
                return self.port
            await asyncio.sleep(0.02)
        raise ScenarioError("server did not report its listen address")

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

    def logs(self) -> str:
        return self.log_path.read_text(encoding="utf-8", errors="replace") if self.log_path.is_file() else ""


def fixture_progress(content: dict) -> dict:
    character = content.get("character", {})
    skills = sorted((character.get("skills") or {}).keys())
    require(len(skills) >= 10, "compiled character skills missing")
    return {
        "level": 5,
        "xp": 0,
        "bag": [{"id": "fixture-starter", "item": "item.moss_iron_spear"}],
        "equipped": "fixture-starter",
        "skills": {skill_id: 1 for skill_id in skills},
        "skill_points": 0,
        "quickbar": ["skill.flame_wheel", "skill.half_moon", "skill.pierce_thrust", "skill.battle_trance"],
        "titles": ["title.night_watch"],
        "title": "title.night_watch",
        "talents": {},
        "pk_mode": "peace",
        "toggles": {},
    }


def create_fixture(base_url: str, container: str, label: str, body: str,
                   map_id: str, x: float, z: float, progress: dict | None) -> dict:
    suffix = uuid.uuid4().hex[:6]
    username = f"wv_{label}_{suffix}"
    password = "nightfall1"
    name = f"战{label}{suffix[:4]}"
    status, registered = api_request(base_url, "POST", "/api/v1/accounts",
                                     body={"username": username, "password": password})
    require(status == 201, f"{label}: account registration failed: {status} {registered}")
    token = registered["session"]["token"]
    status, created = api_request(base_url, "POST", "/api/v1/characters", token,
                                  body={"name": name, "body": body})
    require(status == 201, f"{label}: character creation failed: {status} {created}")
    record = created["character"]
    require(record.get("body") == body, f"{label}: created body mismatch: {record}")
    character_id = record["id"]
    if progress is None:
        sql = (
            f"UPDATE characters SET map_id='{map_id}', position_x={x}, position_z={z}, "
            f"body='{body}', progress_state=NULL, combat_state=NULL, quest_state=NULL "
            f"WHERE character_id='{character_id}'"
        )
    else:
        progress_sql = json.dumps(progress, separators=(",", ":")).replace("'", "''")
        sql = (
            f"UPDATE characters SET map_id='{map_id}', position_x={x}, position_z={z}, "
            f"body='{body}', progress_state='{progress_sql}'::jsonb, combat_state=NULL, quest_state=NULL "
            f"WHERE character_id='{character_id}'"
        )
    psql(container, sql)
    return {"username": username, "password": password, "character": name,
            "character_id": character_id, "body": body}


async def run_client(args, label: str, output: Path, extra: list[str], timeout: float) -> dict:
    env = client_env(output, label)
    log_path = output / f"{label}.log"
    result_path = output / f"{label}.json"
    with log_path.open("w", encoding="utf-8") as log:
        proc = await asyncio.create_subprocess_exec(
            args.godot, "--audio-driver", "Dummy", "--max-fps", "60",
            "--resolution", "960x540", "--rendering-method", "gl_compatibility",
            "--path", args.project, "--script", "res://tests/warrior_versus_smoke.gd",
            "--", *extra, f"--result={result_path}",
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


def client_args(base_url: str, fixture: dict, role: str, prefix: str, output: Path) -> list[str]:
    return [
        f"--server-url={base_url}", f"--username={fixture['username']}",
        f"--password={fixture['password']}", f"--character={fixture['character']}",
        f"--role={role}", f"--expect-body={fixture['body']}",
        f"--expect-asset={'asset.waywatcher_female' if fixture['body'] == 'female' else 'asset.waywatcher'}",
        f"--dir={output}", f"--shots-dir={output / 'shots'}", f"--shot-prefix={prefix}",
    ]


def find_ash_home(container: str, content: dict) -> tuple[str, dict]:
    state = psql_json(container, "SELECT state::text FROM world_combat_state WHERE map_id='map.embermoon_wilds' LIMIT 1")
    require(isinstance(state, dict), f"wilds map state was not checkpointed: {state}")
    spawn = None
    for entry in content["combat"]["map.embermoon_wilds"].get("spawns", []):
        if entry.get("monster") == "monster.ash_hound_alpha":
            spawn = entry
            break
    require(spawn is not None, "ash hound alpha spawn missing from content")
    points = spawn.get("roam_points_xz", [])
    monster = None
    for entry in state.get("monsters", []):
        if entry.get("template") == "monster.ash_hound_alpha":
            monster = entry
            break
    require(monster is not None, f"ash hound alpha missing from checkpoint: {state.get('monsters')}")
    mx, mz = float(monster.get("x", 99)), float(monster.get("z", 99))
    nearest = min(points, key=lambda point: (point[0] - mx) ** 2 + (point[1] - mz) ** 2)
    require(((nearest[0] - mx) ** 2 + (nearest[1] - mz) ** 2) ** 0.5 < 0.8,
            f"boss not at a roam home: monster=({mx},{mz}) points={points}")
    key = f"{int(nearest[0])},{int(nearest[1])}"
    require(key in ASH_FIXTURES, f"no fixture for boss home {key}")
    return key, {"state": monster, "home": nearest}


def check_common(label: str, result: dict, body: str) -> dict:
    notes = result.get("notes", {})
    self_actor = notes.get("self_actor", {})
    peer_actor = notes.get("peer_actor", {})
    expected_asset = "asset.waywatcher_female" if body == "female" else "asset.waywatcher"
    peer_asset = "asset.waywatcher" if body == "female" else "asset.waywatcher_female"
    require(self_actor.get("asset_id") == expected_asset, f"{label}: self rig mismatch: {self_actor}")
    require(self_actor.get("body") == body, f"{label}: self body mismatch: {self_actor}")
    require(peer_actor.get("asset_id") == peer_asset, f"{label}: peer rig mismatch: {peer_actor}")
    require(self_actor.get("has_combat_idle") and self_actor.get("has_run") and self_actor.get("has_revive"),
            f"{label}: self actor missing locomotion/revive clips: {self_actor}")
    require(bool(peer_actor.get("has_combat_idle")), f"{label}: peer actor missing new clips: {peer_actor}")
    require(int(notes.get("frames", {}).get("count", 0)) > 0, f"{label}: frame metrics missing")
    require(result.get("renderer", {}).get("method") == "gl_compatibility", f"{label}: unexpected renderer")
    return notes


async def scenario(args, server: ServerProcess, container: str, output: Path, content: dict) -> dict:
    shots_dir = output / "shots"
    if shots_dir.exists():
        shutil.rmtree(shots_dir)
    shots_dir.mkdir(parents=True, exist_ok=True)
    base_url = f"http://127.0.0.1:{server.port}"
    # Invalid body must be rejected by the API before creating fixtures.
    suffix = uuid.uuid4().hex[:6]
    invalid_user = f"wv_bad_{suffix}"
    status, registered = api_request(base_url, "POST", "/api/v1/accounts",
                                     body={"username": invalid_user, "password": "nightfall1"})
    require(status == 201, f"invalid-body account setup failed: {status} {registered}")
    bad_token = registered["session"]["token"]
    status, bad_reply = api_request(base_url, "POST", "/api/v1/characters", bad_token,
                                    body={"name": f"错体{suffix[:4]}", "body": "robot"})
    require(status == 400 and bad_reply.get("error", {}).get("code") == "invalid_body",
            f"invalid body was not rejected: {status} {bad_reply}")
    progress = fixture_progress(content)

    # 1. Scout at the wilds camp: move once and wait for a committed checkpoint
    #    so the harness can read the randomized field-BOSS home from PostgreSQL.
    scout = create_fixture(base_url, container, "scout", "male", "map.embermoon_wilds", -57.0, 0.0, None)
    t0 = time.monotonic()
    scout_result = await run_client(args, "scout", output, client_args(base_url, scout, "scout", "scout_", output), 60)
    require(scout_result.get("notes", {}).get("moved_m", 0) > 0.2, f"scout movement missing: {scout_result.get('notes')}")
    require(int(scout_result.get("notes", {}).get("checkpoint", {}).get("revision", 0)) > 0,
            f"scout checkpoint missing: {scout_result.get('notes')}")
    print(f"[warrior-versus] scout PASS ({time.monotonic() - t0:.1f}s)", flush=True)
    home_key, boss_info = find_ash_home(container, content)
    fixture_a = ASH_FIXTURES[home_key]
    fixture_b = (fixture_a[0] - 1.8, fixture_a[1] + 0.8)
    print(f"[warrior-versus] boss home {home_key}, fixtures {fixture_a} / {fixture_b}", flush=True)

    # 2. BOSS party: male + female clients.
    boss_a = create_fixture(base_url, container, "bossa", "male", "map.embermoon_wilds",
                            fixture_a[0], fixture_a[1], progress)
    boss_b = create_fixture(base_url, container, "bossb", "female", "map.embermoon_wilds",
                            fixture_b[0], fixture_b[1], progress)
    t1 = time.monotonic()
    boss_results = await asyncio.gather(
        run_client(args, "boss-a", output, client_args(base_url, boss_a, "boss", "boss_a_", output), 120),
        run_client(args, "boss-b", output, client_args(base_url, boss_b, "boss", "boss_b_", output), 120),
    )
    boss_a_notes = check_common("boss-a", boss_results[0], "male")
    boss_b_notes = check_common("boss-b", boss_results[1], "female")
    for label, notes, character in [("boss-a", boss_a_notes, boss_a["character"]),
                                    ("boss-b", boss_b_notes, boss_b["character"])]:
        telegraph = notes.get("telegraph", {})
        require(telegraph.get("shape") in ("cone", "ring") and float(telegraph.get("radius_m", 0)) > 0
                and int(telegraph.get("warning_total", 0)) > 0,
                f"{label}: boss telegraph evidence incomplete: {telegraph}")
        interrupt = notes.get("interrupt", {})
        require(interrupt.get("swing", {}).get("skill") == "skill.wild_charge",
                f"{label}: wild charge swing missing: {interrupt}")
        require(interrupt.get("stun", {}).get("duration_ticks") == 20,
                f"{label}: boss interrupt stun missing: {interrupt}")
        fight = notes.get("fight", {})
        require(fight.get("enrage", {}).get("source", "") != "", f"{label}: enrage event missing: {fight}")
        require(fight.get("death", {}).get("source", "") != "", f"{label}: boss death missing: {fight}")
        require(int(fight.get("own_hits", 0)) > 0 and int(fight.get("own_skill_hits", 0)) > 0,
                f"{label}: own boss damage missing: {fight}")
        require(character in fight.get("contributors", []), f"{label}: player not a boss contributor: {fight}")
        require(len(fight.get("cast_order", [])) >= 2, f"{label}: burst rotation too short: {fight}")
        feel = notes.get("feel", {})
        require(int(feel.get("hitstop", 0)) > 0 and int(feel.get("trails", 0)) > 0
                and int(feel.get("impacts", 0)) > 0,
                f"{label}: combat feel counters missing: {feel}")
    print(f"[warrior-versus] boss duo PASS ({time.monotonic() - t1:.1f}s)", flush=True)

    # 3. PvP: male + female clients outside the camp safe zone.
    pvp_a = create_fixture(base_url, container, "pvpa", "male", "map.embermoon_wilds", -42.0, 0.0, progress)
    pvp_b = create_fixture(base_url, container, "pvpb", "female", "map.embermoon_wilds", -40.7, 0.6, progress)
    t2 = time.monotonic()
    pvp_results = await asyncio.gather(
        run_client(args, "pvp-a", output, client_args(base_url, pvp_a, "pvp", "pvp_a_", output), 90),
        run_client(args, "pvp-b", output, client_args(base_url, pvp_b, "pvp", "pvp_b_", output), 90),
    )
    pvp_a_notes = check_common("pvp-a", pvp_results[0], "male")
    pvp_b_notes = check_common("pvp-b", pvp_results[1], "female")
    free_hit = pvp_a_notes.get("free_hit", {})
    require(int(free_hit.get("hit", {}).get("amount", 0)) > 0, f"pvp-a: free PK hit missing: {free_hit}")
    require(int(free_hit.get("peer_hp_after", 999)) < int(free_hit.get("peer_hp_before", 0)),
            f"pvp-a: free PK hit did not reduce peer hp: {free_hit}")
    require(int(pvp_b_notes.get("free_hit_received", {}).get("amount", 0)) > 0,
            f"pvp-b: free PK hit not observed: {pvp_b_notes.get('free_hit_received')}")
    duel = pvp_a_notes.get("duel", {})
    require(int(duel.get("hits", 0)) >= 1, f"pvp-a: duel hits missing: {duel}")
    require(duel.get("death", {}).get("source", "") == pvp_b["character_id"],
            f"pvp-a: duel death missing: {duel}")
    require(duel.get("finished", {}).get("reason", "") == "finished",
            f"pvp-a: duel settlement missing: {duel}")
    respawn = pvp_b_notes.get("respawn", {})
    require(int(respawn.get("ticks_dead", 0)) >= 20, f"pvp-b: respawn timing invalid: {respawn}")
    require(bool(respawn.get("actor", {}).get("has_revive")), f"pvp-b: revive clip missing: {respawn}")
    require(respawn.get("actor", {}).get("current_action", "") == "revive",
            f"pvp-b: revive clip was not playing after respawn: {respawn}")
    for label, notes in [("pvp-a", pvp_a_notes), ("pvp-b", pvp_b_notes)]:
        feel = notes.get("feel", {})
        require(int(feel.get("hitstop", 0)) > 0 and int(feel.get("trails", 0)) > 0
                and int(feel.get("impacts", 0)) > 0,
                f"{label}: PvP combat feel counters missing: {feel}")
    print(f"[warrior-versus] pvp duel PASS ({time.monotonic() - t2:.1f}s)", flush=True)

    expected_shots = []
    for prefix, names in [("boss_a_", BOSS_SHOTS), ("boss_b_", BOSS_SHOTS),
                          ("pvp_a_", PVP_A_SHOTS), ("pvp_b_", PVP_B_SHOTS)]:
        for name in names:
            image = shots_dir / f"{prefix}{name}.png"
            require(image.is_file() and image.stat().st_size > 4096, f"missing/tiny screenshot: {image.name}")
            expected_shots.append(str(image))

    logs = server.logs()
    require("panic:" not in logs and "fatal error:" not in logs, "server log contains a panic")
    exit_code = await server.stop()
    require(exit_code == 0 and "world shutdown completed" in server.logs(), "server did not shut down cleanly")
    return {
        "result": "pass",
        "boss_home": home_key,
        "boss_checkpoint": boss_info,
        "boss": {"a": boss_a_notes, "b": boss_b_notes},
        "pvp": {"a": pvp_a_notes, "b": pvp_b_notes},
        "free_hit": free_hit,
        "duel": duel,
        "respawn": respawn,
        "shots": expected_shots,
    }


async def run(args, output: Path, container: str, database_url: str) -> dict:
    content = json.loads(Path(args.content).read_text(encoding="utf-8"))
    server = ServerProcess(args, "server", output, database_url)
    started = time.monotonic()
    try:
        await server.start()
        summary = await scenario(args, server, container, output, content)
        environment = {
            "timestamp_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
            "godot": args.godot_version, "server": args.server, "content": args.content,
            "python": platform.python_version(), "platform": platform.platform(),
            "kernel": platform.release(), "cpu_count": os.cpu_count(),
            "display": os.environ.get("DISPLAY", ""),
            "renderer": "Godot gl_compatibility under Xvfb (Mesa llvmpipe software rasterizer); two clients share one Xvfb display",
        }
        summary["environment"] = environment
        report = {"result": "pass", "summary": summary, "seconds": round(time.monotonic() - started, 2),
                  "environment": environment}
        (output / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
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
        container = docker("run", "--detach", "--rm", "--publish", "127.0.0.1::5432",
                           "--env", "POSTGRES_PASSWORD=phase1_test_only", image, capture=True).stdout.strip()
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
        print(f"PASS warrior versus check: {args.output / 'result.json'} ({report['seconds']}s)")
        return report
    except (OSError, RuntimeError, ScenarioError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        print(f"FAIL warrior versus check: {error}", file=sys.stderr)
        sys.exit(1)
    finally:
        if container is not None:
            subprocess.run(["docker", "stop", "--time", "2", container],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


if __name__ == "__main__":
    main()
