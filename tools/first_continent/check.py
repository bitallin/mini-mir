"""Run the First Continent end-to-end acceptance checks against real Go,
PostgreSQL and Godot.

Scenarios (all default):
* fresh      fresh-account continent route through the compiled server: city
             services, safe zone, level gate, portal round-trip, first-drop
             ownership, auto-hunt quest, trade/equip swap and reconnect;
             then a graceful server restart, account/character resume and
             PostgreSQL persistence assertions.
* portals    every compiled continent portal (48 edges) transfers
             through committed checkpoints and verifies destination map/spawn.
* smoke      the shipped Godot client registers a fresh account through
             RealmEntry, walks the city with touch controls, uses all four
             service NPCs, crosses the wilds portal, auto-hunts, picks up and
             equips the rare drop, returns and turns in the quest while
             recording screenshots, frame time, draw calls and memory.
* tour       captures live gameplay screenshots of every First Continent map
             floor and all ten BOSS arenas (field bosses at their randomized
             roam homes, final-floor bosses during real telegraph windups).
* bosses     six-player parties fight all ten continent BOSSes end to end:
             telegraph ring/cone telemetry, enrage, death, contested drop
             race and denial, winner bag, ash-alpha roam respawn and durable
             PostgreSQL boss_kill/pickup claim audits.

Logs, receipts, metrics, screenshots and a result.json report are written
under --output. Exit status is non-zero on any failed check.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import math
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
DUNGEON_BOSS_MAPS = {
    "map.bonecrypt_4",
    "map.drowned_mire_4",
    "map.cinder_forge_4",
    "map.frostcrow_keep_4",
    "map.abyssal_moonwell_4",
}
SMOKE_SHOTS = [
    "01_city_arrival",
    "02_captain_contract",
    "03_city_healer",
    "04_city_portal",
    "05_wilds_arrival",
    "06_wilds_combat",
    "07_bag_equipped",
    "08_wilds_return_portal",
    "09_city_return",
    "10_city_turnin",
]
# Camera-facing standable fixtures around each field BOSS roam point. A
# fixture placed here keeps the BOSS in the upper half of the fixed ARPG
# camera and inside both aggro and interest radii.
FIELD_BOSS_FIXTURES = {
    "monster.ash_hound_alpha": {
        "-18,-24": [-15.47, -20.4], "-13,-31": [-13.69, -27.06], "-26,-18": [-23.47, -14.4],
    },
    "monster.bog_colossus": {
        "-16,28": [-12.24, 29.37], "-10,22": [-8.63, 25.76], "-24,22": [-21.47, 25.6],
    },
    "monster.magma_colossus": {
        "10,26": [12.53, 29.6], "18,30": [16.77, 33.38], "6,18": [8.53, 21.6],
    },
    "monster.frost_roc": {
        "18,-28": [20.53, -24.4], "26,-28": [28.3, -24.72], "8,-24": [10.53, -20.4],
    },
    "monster.eclipse_walker": {
        "54,0": [56.53, 3.6], "60,-4": [62.3, -0.72], "46,-7": [48.53, -3.4],
    },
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


def wait_psql(container: str, sql: str, predicate, timeout: float = 4.0) -> str:
    deadline = time.monotonic() + timeout
    value = ""
    while True:
        value = psql(container, sql)
        if predicate(value) or time.monotonic() >= deadline:
            return value
        time.sleep(0.1)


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
            raise ScenarioError(f"{label}: Godot timed out after {timeout}s\n{(await read_text(log_path))[-2500:]}")
    log_text = await read_text(log_path)
    require(code == 0, f"{label}: Godot exited {code}\n{log_text[-3000:]}")
    require(not ERROR_RE.search(log_text), f"{label}: Godot log contains errors\n{log_text[-3000:]}")
    require(result_path.is_file(), f"{label}: missing result receipt")
    result = json.loads(result_path.read_text(encoding="utf-8"))
    require(result.get("result") == "pass" and not result.get("errors"),
            f"{label}: result failed: {result.get('errors')}")
    return result


async def run_probe(args, base_url: str, database_url: str, scenario: str, output_path: Path,
                    timeout: float, extra: list[str] | None = None) -> tuple[dict, str]:
    log_path = output_path.with_suffix(".log")
    command = [
        args.probe, "-scenario", scenario, "-url", base_url, "-content", args.content,
        "-output", str(output_path),
    ]
    if scenario != "resume":
        command += ["-database-url", database_url]
    if extra:
        command += extra
    with log_path.open("w", encoding="utf-8") as log:
        proc = await asyncio.create_subprocess_exec(
            *command, stdout=log, stderr=asyncio.subprocess.STDOUT,
        )
        try:
            code = await asyncio.wait_for(proc.wait(), timeout=timeout)
        except asyncio.TimeoutError:
            proc.kill()
            await proc.wait()
            raise ScenarioError(f"probe {scenario} timed out after {timeout}s\n{(await read_text(log_path))[-3000:]}")
    log_text = await read_text(log_path)
    require(code == 0, f"probe {scenario} failed ({code})\n{log_text[-3000:]}")
    require(output_path.is_file(), f"probe {scenario} produced no receipt")
    receipt = json.loads(output_path.read_text(encoding="utf-8"))
    require(receipt.get("result") == "pass", f"probe {scenario} did not report pass: {receipt.get('result')}")
    return receipt, log_text


def api_register(base_url: str, container: str, label: str, map_id: str, x: float, z: float,
                 level: int = 26) -> dict:
    suffix = uuid.uuid4().hex[:6]
    username = f"tour_{suffix}_{label}"
    password = "nightfall1"
    name = f"巡{label}{suffix[:4]}"

    def post(path: str, body: dict, token: str = "") -> dict:
        headers = {"Content-Type": "application/json"}
        if token:
            headers["Authorization"] = f"Bearer {token}"
        request = urllib.request.Request(
            base_url + path, data=json.dumps(body).encode("utf-8"), headers=headers, method="POST",
        )
        try:
            with urllib.request.urlopen(request, timeout=10) as response:
                return json.loads(response.read().decode("utf-8"))
        except urllib.error.HTTPError as error:
            raise ScenarioError(f"fixture API {path} failed {error.code}: {error.read().decode('utf-8', 'replace')}")

    registered = post("/api/v1/accounts", {"username": username, "password": password})
    token = registered["session"]["token"]
    created = post("/api/v1/characters", {"name": name}, token)
    character_id = created["character"]["id"]
    progress = {
        "level": level, "xp": 0,
        "bag": [
            {"id": "fixture-starter", "item": "item.moss_iron_spear"},
            {"id": "fixture-weapon", "item": "item.erinys_moonblade"},
        ],
        "equipped": "fixture-weapon",
    }
    progress_sql = json.dumps(progress, separators=(",", ":")).replace("'", "''")
    psql(container, (
        f"UPDATE characters SET map_id='{map_id}', position_x={x}, position_z={z}, "
        f"progress_state='{progress_sql}'::jsonb, combat_state=NULL, quest_state=NULL "
        f"WHERE character_id='{character_id}'"
    ))
    return {"username": username, "password": password, "character": name, "character_id": character_id}


def movement_radius_target(receipt: dict) -> None:
    pos = receipt.get("position", [])
    require(isinstance(pos, list) and len(pos) == 2 and all(math.isfinite(float(v)) for v in pos),
            f"invalid persisted position: {pos}")


async def scenario_fresh(args, server: ServerProcess, container: str, database_url: str, output: Path) -> dict:
    probe_dir = output / "probe"
    probe_dir.mkdir(parents=True, exist_ok=True)
    base_url = f"http://127.0.0.1:{server.port}"
    fresh, _ = await run_probe(args, base_url, database_url, "fresh", probe_dir / "fresh.json", 280)
    character = fresh["character"]
    require(int(character.get("level", 0)) >= 2, f"fresh character did not level: {character}")
    require(character.get("equipped_item") == "item.gravewarden_axe",
            f"fresh trade/equip item mismatch: {character}")
    require(character.get("quest_active") == "quest.embermoon_02_crypt_captain",
            f"fresh next quest mismatch: {character}")
    require(fresh["services"]["healed"].get("reason") == "healed", "healer service event missing")
    require(fresh["services"]["supplied"].get("reason") == "supplied", "supply service event missing")
    require(fresh["services"].get("trade_unavailable") is True,
            "empty trade denial missing")
    require(fresh["level_gate"].get("reason") == "level_too_low", "city portal level gate missing")
    first = fresh["first_drop"]
    require(first.get("item") == "item.cryptbone_blade" and first.get("helper_denied") == "not_owner"
            and first.get("owner") == character["character_id"],
            f"first drop ownership evidence mismatch: {first}")
    require(fresh["wilds_pickup"].get("source") == character["character_id"], "owner pickup event missing")
    hunt = fresh["auto_hunt"]
    require(int(hunt.get("level", 0)) >= 2 and hunt.get("final_progress") == [5, 2],
            f"auto hunt quest progress mismatch: {hunt}")
    require(fresh["transfers"]["city_to_wilds"]["MapID"] == "map.embermoon_wilds"
            and fresh["transfers"]["wilds_to_city"]["MapID"] == "map.embermoon_city",
            f"city/wilds portal transfers mismatch: {fresh['transfers']}")
    turnin = fresh["quest_turnin"]
    require(turnin.get("reason") == "completed" and turnin.get("quest") == "quest.embermoon_01_ash_hunt"
            and int(turnin.get("amount", 0)) == 180, f"quest turn-in mismatch: {turnin}")
    require(fresh["quest_next"].get("reason") == "accepted"
            and fresh["quest_next"].get("quest") == "quest.embermoon_02_crypt_captain",
            f"next quest accept mismatch: {fresh['quest_next']}")
    require(fresh["trade"]["event"].get("reason") == "traded"
            and fresh["trade"]["from_item"] == "item.cryptbone_blade"
            and fresh["trade"]["to_item"] == "item.gravewarden_axe"
            and int(fresh["trade"]["peer_attack_bonus"]) == 18, f"merchant trade mismatch: {fresh['trade']}")
    require(int(fresh["equip"]["attack_delta"]) == 18, f"equip attack delta mismatch: {fresh['equip']}")
    reconnect = fresh["reconnect"]
    require(reconnect["quest"].get("id") == "quest.embermoon_02_crypt_captain",
            f"reconnect quest mismatch: {reconnect}")
    require(int(reconnect["growth"].get("level", 0)) == int(character["level"])
            and reconnect["growth"].get("equipped") == character["equipped_instance"],
            f"reconnect growth mismatch: {reconnect}")

    char_id = character["character_id"]
    schema_version = int(psql(container, "SELECT max(version) FROM schema_migrations") or "0")
    require(schema_version >= 8, f"schema version is {schema_version}, expected >= 8")
    row = psql_json(container, f"SELECT json_build_object("
                               f"'map_id', map_id, 'x', position_x, 'z', position_z, "
                               f"'progress', progress_state, 'quest', quest_state)::text "
                               f"FROM characters WHERE character_id='{char_id}'")
    require(row["map_id"] == "map.embermoon_city", f"fresh persisted map mismatch: {row['map_id']}")
    progress = row["progress"]
    require(int(progress.get("level", 0)) == int(character["level"]),
            f"fresh persisted level mismatch: {progress}")
    require(progress.get("equipped") == character["equipped_instance"],
            f"fresh persisted equipped mismatch: {progress}")
    equipped_item = next((entry.get("item") for entry in progress.get("bag", [])
                          if entry.get("id") == progress.get("equipped")), "")
    require(equipped_item == "item.gravewarden_axe", f"persisted equipped item mismatch: {progress}")
    quest_entry = row["quest"]["quests"]["quest.embermoon_02_crypt_captain"]
    require(quest_entry.get("status") == "active", f"persisted next quest mismatch: {row['quest']}")
    claim = psql(container, (
        f"SELECT character_id || '|' || map_id || '|' || item_id FROM pickup_claims "
        f"WHERE character_id='{char_id}' AND drop_id='{first['id']}'"
    ))
    require(claim == f"{char_id}|map.embermoon_wilds|item.cryptbone_blade",
            f"first drop pickup claim mismatch: {claim!r}")
    audits = psql(container, (
        f"SELECT coalesce(string_agg(detail->>'portal', ',' ORDER BY created_at), '') FROM settlement_audit "
        f"WHERE subject_id='{char_id}' AND kind='transfer'"
    ))
    require("portal.city_to_wild" in audits and "portal.wild_to_city" in audits,
            f"fresh transfer audits mismatch: {audits!r}")
    checkpoint_maps = psql(container, (
        f"SELECT coalesce(string_agg(DISTINCT map_id, ','), '') FROM position_checkpoints "
        f"WHERE character_id='{char_id}'"
    ))
    require("map.embermoon_city" in checkpoint_maps and "map.embermoon_wilds" in checkpoint_maps,
            f"fresh checkpoint maps mismatch: {checkpoint_maps!r}")

    # Restart the server and prove account login + character resume restores
    # the durable continent state.
    exit_code = await server.stop()
    require(exit_code == 0 and "world shutdown completed" in await server.logs(),
            "fresh server did not shut down cleanly")
    restarted_port = await server.start()
    require(restarted_port == server.port, "restarted server moved ports")
    await asyncio.sleep(0.2)
    resume, _ = await run_probe(
        args, base_url, database_url, "resume", probe_dir / "resume.json", 40,
        ["-username", character["username"], "-password", character["password"], "-character-id", char_id],
    )
    require(resume.get("map_id") == "map.embermoon_city", f"resume map mismatch: {resume}")
    movement_radius_target(resume)
    require(math.hypot(float(resume["position"][0]) - float(character["position"][0]),
                       float(resume["position"][1]) - float(character["position"][1])) <= 1.2,
            f"resume position drifted from last checkpoint: {resume['position']} vs {character['position']}")
    growth = resume["growth"]
    require(int(growth.get("level", 0)) == int(character["level"])
            and growth.get("equipped") == character["equipped_instance"]
            and int(growth.get("attack", 0)) == int(character["attack"]),
            f"resume growth mismatch: {growth} vs {character}")
    require(resume["quest"].get("id") == "quest.embermoon_02_crypt_captain"
            and resume["quest"].get("status") == "active",
            f"resume quest mismatch: {resume['quest']}")
    require(resume.get("alive") is True and int(resume.get("hp", 0)) > 0, f"resume alive/hp mismatch: {resume}")
    return {
        "fresh": fresh,
        "resume": resume,
        "persisted": {
            "schema_version": schema_version,
            "character_map": row["map_id"],
            "level": progress.get("level"),
            "equipped_item": equipped_item,
            "quest_active": quest_entry.get("status"),
            "first_drop_claim": claim,
            "transfer_portals": audits,
            "checkpoint_maps": checkpoint_maps,
        },
    }


async def scenario_portals(args, server: ServerProcess, database_url: str, output: Path) -> dict:
    probe_dir = output / "probe"
    probe_dir.mkdir(parents=True, exist_ok=True)
    base_url = f"http://127.0.0.1:{server.port}"
    receipt, _ = await run_probe(args, base_url, database_url, "portals", probe_dir / "portals.json", 220)
    portals = receipt.get("portals", [])
    require(receipt.get("count") == 48 and len(portals) == 48,
            f"expected 44 continent portals, got {receipt.get('count')}/{len(portals)}")
    ids = [entry.get("portal") for entry in portals]
    require(len(set(ids)) == 48, "portal ids are not unique")
    for entry in portals:
        require(entry.get("notice") == entry.get("to"), f"portal notice mismatch: {entry}")
        arrival = entry.get("arrival", [])
        target = entry.get("target_spawn", [])
        require(len(arrival) == 2 and len(target) == 2, f"portal arrival missing: {entry}")
        require(math.hypot(float(arrival[0]) - float(target[0]), float(arrival[1]) - float(target[1])) <= 1.2,
                f"portal arrival drifted from target spawn: {entry}")
        require(float(entry.get("seconds", 0)) > 0, f"portal timing missing: {entry}")
    maps_connected = sorted({entry["from"] for entry in portals} | {entry["to"] for entry in portals})
    require(set(MAP_IDS).issubset(set(maps_connected)),
            f"portals do not cover all maps: {sorted(set(MAP_IDS) - set(maps_connected))}")
    return receipt


async def scenario_smoke(args, server: ServerProcess, container: str, output: Path) -> dict:
    smoke_dir = output / "smoke"
    shots_dir = smoke_dir / "shots"
    if smoke_dir.exists():
        shutil.rmtree(smoke_dir)
    shots_dir.mkdir(parents=True, exist_ok=True)
    suffix = uuid.uuid4().hex[:6]
    base_url = f"http://127.0.0.1:{server.port}"
    extra = [
        f"--server-url={base_url}",
        f"--username=smoke_{suffix}",
        "--password=nightfall1",
        "--character=余烬旅者",
        f"--dir={smoke_dir}",
        f"--shots-dir={shots_dir}",
    ]
    result = await run_godot(args, "client-smoke", smoke_dir, extra, "res://tests/continent_smoke.gd", 240)
    notes = result.get("notes", {})
    for name in SMOKE_SHOTS:
        image = shots_dir / f"{name}.png"
        require(image.is_file() and image.stat().st_size > 4096, f"smoke screenshot missing/tiny: {name}")
    hunt = notes.get("wilds_hunt", {})
    require(hunt.get("progress") == [5, 2], f"smoke auto-hunt progress mismatch: {hunt}")
    require(hunt.get("first_drop_item") == "item.cryptbone_blade" and int(hunt.get("first_drop_slot", -1)) >= 0,
            f"smoke first drop missing from bag: {hunt}")
    require(any(entry.get("item") == "item.cryptbone_blade" for entry in hunt.get("bag_items", [])),
            "smoke first drop not in bag items")
    require(notes["service_healer"]["event"].get("reason") == "healed"
            and "月泉" in notes["service_healer"].get("dialogue_text", ""),
            f"smoke healer service mismatch: {notes.get('service_healer')}")
    require(notes["service_quartermaster"]["event"].get("reason") == "supplied",
            "smoke quartermaster service mismatch")
    require(notes["service_merchant_empty"]["event"].get("reason") == "trade_unavailable",
            "smoke merchant unavailable service mismatch")
    equip = notes.get("equip", {})
    require(int(equip.get("attack_delta", 0)) > 0 and equip.get("equipped") == equip.get("item_id"),
            f"smoke bag equip mismatch: {equip}")
    clear = notes.get("return_clear", {})
    require("kills" in clear, f"smoke return cleanup receipt missing: {clear}")
    turnin = notes.get("turnin", {})
    require(turnin.get("event", {}).get("reason") == "completed"
            and turnin.get("event", {}).get("quest") == "quest.embermoon_01_ash_hunt"
            and int(turnin.get("event", {}).get("amount", 0)) == 180,
            f"smoke quest turn-in mismatch: {turnin.get('event')}")
    require(turnin.get("receipt", {}).get("map_id") == "map.embermoon_city",
            "smoke turn-in map mismatch")
    require(turnin.get("receipt", {}).get("quest", {}).get("id") == "quest.embermoon_02_crypt_captain",
            f"smoke next contract mismatch: {turnin.get('receipt', {}).get('quest')}")
    frames = notes.get("frames", {})
    require(int(frames.get("count", 0)) > 0 and int(frames.get("peak_draw_calls", 0)) > 0,
            f"smoke frame metrics missing: {frames}")
    renderer = result.get("renderer", {})
    require(renderer.get("method") == "gl_compatibility", f"unexpected renderer: {renderer}")
    character_id = turnin.get("receipt", {}).get("self_id", "")
    require(re.fullmatch(r"[0-9a-fA-F-]{36}", character_id) is not None,
            f"smoke character id missing: {character_id!r}")
    row = psql_json(container, (
        f"SELECT json_build_object('map_id', map_id, 'progress', progress_state, 'quest', quest_state)::text "
        f"FROM characters WHERE character_id='{character_id}'"
    ))
    require(row and row["map_id"] == "map.embermoon_city", f"smoke persisted map mismatch: {row}")
    require(int(row["progress"].get("level", 0)) >= 2, f"smoke persisted level mismatch: {row['progress']}")
    equipped = row["progress"].get("equipped", "")
    equipped_item = next((entry.get("item") for entry in row["progress"].get("bag", [])
                          if entry.get("id") == equipped), "")
    require(equipped_item == "item.cryptbone_blade", f"smoke persisted equipment mismatch: {row['progress']}")
    quest_entry = row["quest"]["quests"]["quest.embermoon_01_ash_hunt"]
    require(quest_entry.get("status") == "completed", f"smoke persisted quest mismatch: {row['quest']}")
    claims = int(psql(container, f"SELECT count(*) FROM pickup_claims WHERE character_id='{character_id}'") or "0")
    require(claims >= 1, "smoke durable pickup claims missing")
    summary = {
        "result": "pass",
        "result_path": str(smoke_dir / "client-smoke.json"),
        "shots": SMOKE_SHOTS,
        "notes": notes,
        "renderer": renderer,
        "persisted": {"map_id": row["map_id"], "level": row["progress"].get("level"), "equipped_item": equipped_item,
                      "quest_status": quest_entry.get("status"), "pickup_claims": claims},
    }
    (smoke_dir / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return summary


def field_boss_homes(container: str, content: dict) -> dict[str, list[float]]:
    state = psql_json(container, "SELECT state::text FROM world_combat_state WHERE map_id='map.embermoon_wilds' LIMIT 1")
    roam = {}
    for spawn in content["combat"]["map.embermoon_wilds"].get("spawns", []):
        if len(spawn.get("roam_points_xz", [])) > 1:
            roam[spawn["id"]] = spawn["roam_points_xz"]
    homes = {}
    if state:
        by_id = {monster.get("id"): monster for monster in state.get("monsters", [])}
        for actor_id, points in roam.items():
            monster = by_id.get(actor_id)
            if not monster:
                continue
            nearest = min(points, key=lambda point: math.hypot(point[0] - monster["x"], point[1] - monster["z"]))
            homes[actor_id] = [round(float(nearest[0]), 2), round(float(nearest[1]), 2)]
    return homes


async def wait_field_boss_homes(container: str, content: dict, timeout: float = 20.0) -> dict[str, list[float]]:
    deadline = time.monotonic() + timeout
    last = {}
    while time.monotonic() < deadline:
        last = field_boss_homes(container, content)
        if len(last) == 5:
            state = psql_json(container, "SELECT state::text FROM world_combat_state WHERE map_id='map.embermoon_wilds' LIMIT 1")
            by_id = {monster.get("id"): monster for monster in state.get("monsters", [])} if state else {}
            ok = True
            for actor_id, home in last.items():
                monster = by_id.get(actor_id, {})
                if monster.get("state") not in ("idle", "return") or int(monster.get("hp", 0)) <= 0:
                    ok = False
                    break
                if math.hypot(float(monster.get("x", 99)) - home[0], float(monster.get("z", 99)) - home[1]) > 0.6:
                    ok = False
                    break
            if ok:
                return last
        await asyncio.sleep(0.5)
    raise ScenarioError(f"field bosses did not settle near roam homes: {last}")


def find_roam_home(home: list[float], points: list[list[float]]) -> str:
    nearest = min(points, key=lambda point: math.hypot(point[0] - home[0], point[1] - home[1]))
    require(math.hypot(nearest[0] - home[0], nearest[1] - home[1]) < 0.8,
            f"boss home {home} is not on a roam point {points}")
    return f"{int(nearest[0]) if float(nearest[0]).is_integer() else nearest[0]},{int(nearest[1]) if float(nearest[1]).is_integer() else nearest[1]}"


async def scenario_tour(args, server: ServerProcess, container: str, database_url: str,
                        content: dict, output: Path) -> dict:
    require(bool(os.environ.get("DISPLAY")), "tour scenario requires DISPLAY (run under xvfb-run)")
    tour_dir = output / "tour"
    shots_dir = tour_dir / "shots"
    if tour_dir.exists():
        shutil.rmtree(tour_dir)
    shots_dir.mkdir(parents=True, exist_ok=True)
    base_url = f"http://127.0.0.1:{server.port}"
    shots: list[dict] = []

    async def capture(name: str, map_id: str, x: float, z: float, style_id: str,
                      wait_boss: str = "", min_attack: int = 0, sample_ms: int = 1600,
                      expect_telegraph: dict | None = None) -> None:
        fixture = api_register(base_url, container, name[:10], map_id, x, z)
        extra = [
            f"--server-url={base_url}",
            f"--username={fixture['username']}",
            f"--password={fixture['password']}",
            f"--character={fixture['character']}",
            f"--expect-map={map_id}",
            f"--expect-style={style_id}",
            f"--shot-dir={shots_dir}",
            f"--shot-name={name}",
            f"--sample-ms={sample_ms}",
        ]
        if wait_boss:
            extra += [f"--wait-boss={wait_boss}", f"--min-attack-count={min_attack}", "--require-telegraph=1"]
        result = await run_godot(args, f"tour-{name}", tour_dir, extra,
                                 "res://tests/continent_visual_tour.gd", 80)
        image = shots_dir / f"{name}.png"
        require(image.is_file() and image.stat().st_size > 4096, f"tour screenshot missing/tiny: {name}")
        notes = result.get("notes", {})
        require(notes.get("map_id") == map_id, f"tour map mismatch {name}: {notes.get('map_id')}")
        require(notes.get("style_id") == style_id, f"tour style mismatch {name}: {notes.get('style_id')}")
        require(notes.get("has_minimap") is True, f"tour minimap missing {name}")
        if wait_boss:
            telegraph = notes.get("telegraph", {})
            require(telegraph.get("template") == wait_boss and telegraph.get("ring_material_present") is True,
                    f"tour telegraph missing for {name}: {telegraph}")
            require(int(telegraph.get("attack_count", 0)) >= min_attack,
                    f"tour telegraph attack count low for {name}: {telegraph}")
            if expect_telegraph:
                require(telegraph.get("shape") == expect_telegraph["shape"]
                        and abs(float(telegraph.get("radius_m", 0)) - float(expect_telegraph["radius_m"])) < 0.2,
                        f"tour telegraph shape/radius mismatch for {name}: {telegraph} vs {expect_telegraph}")
        frames = notes.get("frames", {})
        require(int(frames.get("count", 0)) > 0 and int(frames.get("peak_draw_calls", 0)) > 0,
                f"tour frame metrics missing {name}")
        shots.append({
            "name": name, "map_id": map_id, "style_id": style_id,
            "map_name": notes.get("map_name"),
            "image": str(image), "bytes": image.stat().st_size,
            "portals": len(notes.get("portal_labels", [])),
            "npcs": len(notes.get("npcs", [])),
            "monsters": len(notes.get("monsters", [])),
            "telegraph": notes.get("telegraph"),
            "frames": frames,
        })
        print(f"[first-continent-tour] {name} ok ({frames.get('p50_ms')}ms p50, "
              f"{frames.get('peak_draw_calls')} draw calls)", flush=True)

    # Main city, portal court and wilds overview.
    await capture("city_fountain", "map.embermoon_city", 3.8, 4.2, "scene.embermoon_city")
    await capture("city_portal_court", "map.embermoon_city", 0.0, -18.2, "scene.embermoon_city")
    await capture("wilds_road", "map.embermoon_wilds", -44.0, 1.5, "scene.embermoon_wilds")
    await capture("wilds_hidden", "map.embermoon_wilds", 60.5, -29.5, "scene.embermoon_wilds")

    # Dungeon floors: entrance rooms and final-floor BOSS windups.
    floor_fixtures = [
        ("bonecrypt_1", "map.bonecrypt_1", "scene.bonecrypt_1", -11.62, 3.93, "", 0, None),
        ("bonecrypt_2", "map.bonecrypt_2", "scene.bonecrypt_2", 26, -10, "", 0, None),
        ("bonecrypt_3", "map.bonecrypt_3", "scene.bonecrypt_3", 0, 25, "", 0, None),
        ("bonecrypt_4_boss", "map.bonecrypt_4", "scene.bonecrypt_4", 26.75, 3.93,
         "monster.bishop_morgen", 2, {"shape": "ring", "radius_m": 3.8}),
        ("drowned_mire_1", "map.drowned_mire_1", "scene.drowned_mire_1", -30, 0, "", 0, None),
        ("drowned_mire_2", "map.drowned_mire_2", "scene.drowned_mire_2", -30, 0, "", 0, None),
        ("drowned_mire_3", "map.drowned_mire_3", "scene.drowned_mire_3", -30, 0, "", 0, None),
        ("drowned_mire_4_boss", "map.drowned_mire_4", "scene.drowned_mire_4", 30, 0,
         "monster.mire_matriarch", 1, {"shape": "cone", "radius_m": 3.6}),
        ("cinder_forge_1", "map.cinder_forge_1", "scene.cinder_forge_1", -10.0, 0.0, "", 0, None),
        ("cinder_forge_2", "map.cinder_forge_2", "scene.cinder_forge_2", -10.0, 0.0, "", 0, None),
        ("cinder_forge_3", "map.cinder_forge_3", "scene.cinder_forge_3", -16.0, 0.0, "", 0, None),
        ("cinder_forge_4_boss", "map.cinder_forge_4", "scene.cinder_forge_4", 18.0, 10.0,
         "monster.forge_tyrant", 2, {"shape": "ring", "radius_m": 4.8}),
        ("frostcrow_keep_1", "map.frostcrow_keep_1", "scene.frostcrow_keep_1", 10.0, -19.0, "", 0, None),
        ("frostcrow_keep_2", "map.frostcrow_keep_2", "scene.frostcrow_keep_2", 22.0, 25.0, "", 0, None),
        ("frostcrow_keep_3", "map.frostcrow_keep_3", "scene.frostcrow_keep_3", 14.0, 0.0, "", 0, None),
        ("frostcrow_keep_4_boss", "map.frostcrow_keep_4", "scene.frostcrow_keep_4", 26.75, 3.93,
         "monster.frost_duchess", 1, {"shape": "cone", "radius_m": 3.7}),
        ("abyssal_moonwell_1", "map.abyssal_moonwell_1", "scene.abyssal_moonwell_1", 10.0, 12.0, "", 0, None),
        ("abyssal_moonwell_2", "map.abyssal_moonwell_2", "scene.abyssal_moonwell_2", 8.0, -12.0, "", 0, None),
        ("abyssal_moonwell_3", "map.abyssal_moonwell_3", "scene.abyssal_moonwell_3", 12.0, 8.0, "", 0, None),
        ("abyssal_moonwell_4_boss", "map.abyssal_moonwell_4", "scene.abyssal_moonwell_4", 14.0, 10.0,
         "monster.abyss_moonlord", 2, {"shape": "ring", "radius_m": 5.2}),
    ]
    for name, map_id, style_id, x, z, boss, minimum, expected in floor_fixtures:
        if boss and content["combat"][map_id].get("random_spawn"):
            state = psql_json(container, "SELECT state::text FROM world_combat_state "
                              f"WHERE map_id='{map_id}' AND instance_slot=0 ORDER BY updated_at DESC LIMIT 1")
            current = next(m for m in state["monsters"] if m["template"] == boss)
            x, z = current["x"], current["z"]
        await capture(name, map_id, x, z, style_id, boss, minimum, expect_telegraph=expected)

    # Five roaming field BOSSes in the wilds at their live roam homes.
    homes = await wait_field_boss_homes(container, content)
    wilds_spawns = content["combat"]["map.embermoon_wilds"].get("spawns", [])
    for spawn in wilds_spawns:
        if len(spawn.get("roam_points_xz", [])) <= 1:
            continue
        actor_id = spawn["id"]
        template = spawn["monster"]
        home = homes[actor_id]
        key = find_roam_home(home, spawn["roam_points_xz"])
        fixture_pos = FIELD_BOSS_FIXTURES[template][key]
        boss_name = template.split(".")[-1]
        stats = content["combat"]["map.embermoon_wilds"]["monsters"][template]["stats"]
        base_shape = stats.get("shape", "cone")
        base_radius = float(stats["attack_radius_m"])
        boss_rules = content["combat"]["map.embermoon_wilds"]["monsters"][template].get("boss", {})
        min_attack = 1 if int(boss_rules.get("nova_every_attacks", 0)) > 0 else 0
        await capture(
            f"wilds_boss_{boss_name}", "map.embermoon_wilds", fixture_pos[0], fixture_pos[1],
            "scene.embermoon_wilds", template, min_attack,
            expect_telegraph={"shape": base_shape, "radius_m": base_radius},
        )
    summary = {"result": "pass", "count": len(shots), "shots": shots, "field_boss_homes": homes}
    (tour_dir / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return summary


async def scenario_bosses(args, server: ServerProcess, container: str, content: dict,
                          database_url: str, output: Path) -> dict:
    probe_dir = output / "probe"
    probe_dir.mkdir(parents=True, exist_ok=True)
    base_url = f"http://127.0.0.1:{server.port}"
    receipt, _ = await run_probe(args, base_url, database_url, "bosses", probe_dir / "bosses.json", 500)
    bosses = receipt.get("bosses", [])
    require(receipt.get("count") == 10 and len(bosses) == 10,
            f"expected 10 BOSS receipts, got {receipt.get('count')}/{len(bosses)}")
    keys = [(entry.get("map"), entry.get("id")) for entry in bosses]
    templates = [entry.get("template") for entry in bosses]
    require(len(set(keys)) == 10, f"BOSS (map, id) keys are not unique: {keys}")
    require(len(set(templates)) == 10, f"BOSS templates are not unique: {templates}")
    field = [entry for entry in bosses if entry.get("map") == "map.embermoon_wilds"]
    dungeon = [entry for entry in bosses if entry.get("map") in DUNGEON_BOSS_MAPS]
    require(len(field) == 5, f"expected five field BOSSes, got {len(field)}")
    require(len(dungeon) == 5 and {entry["map"] for entry in dungeon} == DUNGEON_BOSS_MAPS,
            f"expected one final-floor BOSS in each dangerous map: {[entry['map'] for entry in dungeon]}")
    boss_maps = {}
    continent_maps = set(MAP_IDS)
    for map_id, combat in content["combat"].items():
        if map_id not in continent_maps or not isinstance(combat, dict):
            continue
        for spawn in combat.get("spawns", []):
            rules = (combat.get("monsters") or {}).get(spawn["monster"], {})
            if rules.get("boss"):
                boss_maps[(map_id, spawn["id"])] = (map_id, spawn, rules)
    require(set(keys) == set(boss_maps), f"BOSS coverage mismatch: {sorted(set(keys) ^ set(boss_maps))}")
    schema_version = int(psql(container, "SELECT max(version) FROM schema_migrations") or "0")
    for entry in bosses:
        boss_id = entry["id"]
        map_id = entry.get("map", "")
        require((map_id, boss_id) in boss_maps, f"unknown BOSS map/id in receipt: {map_id}/{boss_id}")
        map_id, spawn, rules = boss_maps[(map_id, boss_id)]
        require(entry["map"] == map_id and entry["template"] == spawn["monster"], f"BOSS identity mismatch: {entry}")
        require(int(entry["max_hp"]) == int(rules["stats"]["max_hp"]), f"BOSS max hp mismatch: {entry}")
        require(int(entry.get("party", 0)) == 6, f"BOSS party size mismatch: {entry}")
        require(entry["death"].get("kind") == "death" and entry["death"].get("source") == boss_id,
                f"BOSS death event missing: {entry}")
        require(entry["enrage"].get("kind") == "enrage" and entry["enrage"].get("source") == boss_id,
                f"BOSS enrage event missing: {entry}")
        telemetry = entry.get("telemetry", [])
        base_shape = entry["base_shape"]
        base_radius = float(entry["base_radius"])
        base_seen = any(item.get("shape") == base_shape and abs(float(item.get("radius_m", 0)) - base_radius) < 0.16
                        and int(item.get("warning_total", 0)) > 0 for item in telemetry)
        require(base_seen, f"BOSS base telegraph telemetry missing: {entry}")
        nova_every = int(entry.get("nova_every", 0))
        if nova_every > 0:
            nova_radius = float(entry["nova_radius"])
            nova_seen = any(item.get("shape") == "ring" and abs(float(item.get("radius_m", 0)) - nova_radius) < 0.16
                            and int(item.get("attack_count", 0)) >= nova_every
                            and int(item.get("attack_count", 0)) % nova_every == 0 for item in telemetry)
            require(nova_seen, f"BOSS nova ring telemetry missing: {entry}")
        drop = entry["drop"]
        require(drop.get("owner") == "", f"BOSS drop is not contested: {drop}")
        require(entry["pickup"].get("kind") == "pickup" and entry["pickup"].get("source") == entry["winner"]
                and entry["pickup"].get("drop") == drop.get("id"), f"BOSS pickup receipt mismatch: {entry}")
        require(entry["denied"].get("kind") == "denied" and entry["denied"].get("source") == entry["loser"]
                and entry["denied"].get("drop") == drop.get("id")
                and entry["denied"].get("reason") in ("drop_gone", "drop_claimed", "already_claimed"),
                f"BOSS denied receipt mismatch: {entry}")
        require(entry["winner"] != entry["loser"], f"BOSS racers not distinct: {entry}")
        require(int(rules["timings"]["respawn_ticks"]) > 0, f"BOSS respawn timing missing: {boss_id}")
        if entry.get("respawn", {}).get("checked"):
            respawn = entry["respawn"]
            require(respawn.get("roam_matched") is True and respawn.get("moved") is True,
                    f"roaming BOSS respawn checks failed: {respawn}")
            ticks = int(respawn.get("ticks", 0))
            expected_ticks = int(rules["timings"]["respawn_ticks"])
            require(abs(ticks - expected_ticks) <= 4,
                    f"BOSS respawn timing mismatch: {ticks} vs {expected_ticks}")
        # PostgreSQL audit for this boss kill and atomic pickup claim. Several
        # dungeon maps share the spawn id actor.boss.0/drop.1, so the map id is
        # part of the lookup key.
        audit_sql = (
            "SELECT json_build_object('subject_id', subject_id, 'target_id', target_id, 'map_id', map_id, "
            "'drop_id', drop_id, 'item_id', item_id, 'detail', detail)::text "
            "FROM settlement_audit WHERE kind='boss_kill' "
            f"AND subject_id='{boss_id}' AND map_id='{map_id}' AND drop_id='{drop.get('id')}'"
        )
        audit_raw = wait_psql(container, audit_sql, lambda value: bool(value.strip()))
        audit = json.loads(audit_raw) if audit_raw else None
        require(audit is not None, f"boss_kill settlement audit missing for {boss_id} in {map_id}")
        require(audit["map_id"] == map_id and audit["item_id"] == drop.get("item")
                and audit["target_id"] == entry["death"].get("target"),
                f"boss_kill audit mismatch: {audit}")
        contributors = audit["detail"].get("contributors", {}) if audit.get("detail") else {}
        require(len(contributors) >= 2 and all(int(value) > 0 for value in contributors.values()),
                f"boss_kill contributors missing: {audit['detail']}")
        require(entry["winner"] in contributors, f"BOSS winner not a contributor: {entry['winner']} {contributors}")
        claim_sql = (
            f"SELECT character_id || '|' || map_id || '|' || item_id FROM pickup_claims "
            f"WHERE drop_id='{drop.get('id')}' AND map_id='{map_id}'"
        )
        expected_claim = f"{entry['winner']}|{map_id}|{drop.get('item')}"
        claim = wait_psql(container, claim_sql, lambda value: value.strip() == expected_claim)
        require(claim == expected_claim,
                f"BOSS pickup claim mismatch: {claim!r} expected winner {entry['winner']}")
    audit_count = int(wait_psql(
        container, "SELECT count(*) FROM settlement_audit WHERE kind='boss_kill'",
        lambda value: value.strip() == "10",
    ) or "0")
    require(audit_count == 10, f"expected exactly 10 boss_kill audits, got {audit_count}")
    require(schema_version >= 8, f"schema version is {schema_version}, expected >= 8")
    return receipt


async def run(args, output: Path, container: str, database_url: str) -> dict:
    content = json.loads(Path(args.content).read_text(encoding="utf-8"))
    server = ServerProcess(args, "server", output, database_url)
    started = time.monotonic()
    report = {"result": "pass", "scenarios": {}}
    try:
        await server.start()
        selected = args.scenarios
        if "fresh" in selected:
            t0 = time.monotonic()
            report["fresh"] = await scenario_fresh(args, server, container, database_url, output)
            report["scenarios"]["fresh"] = {"seconds": round(time.monotonic() - t0, 2)}
            print(f"[first-continent-check] fresh+resume PASS ({report['scenarios']['fresh']['seconds']}s)", flush=True)
        if "portals" in selected:
            t0 = time.monotonic()
            report["portals"] = await scenario_portals(args, server, database_url, output)
            report["scenarios"]["portals"] = {"seconds": round(time.monotonic() - t0, 2)}
            print(f"[first-continent-check] portals PASS ({report['scenarios']['portals']['seconds']}s)", flush=True)
        if "smoke" in selected:
            t0 = time.monotonic()
            report["smoke"] = await scenario_smoke(args, server, container, output)
            report["scenarios"]["smoke"] = {"seconds": round(time.monotonic() - t0, 2)}
            print(f"[first-continent-check] smoke PASS ({report['scenarios']['smoke']['seconds']}s)", flush=True)
        if "tour" in selected:
            t0 = time.monotonic()
            report["tour"] = await scenario_tour(args, server, container, database_url, content, output)
            report["scenarios"]["tour"] = {"seconds": round(time.monotonic() - t0, 2)}
            print(f"[first-continent-check] tour PASS ({report['scenarios']['tour']['seconds']}s)", flush=True)
        if "bosses" in selected:
            # Make sure roaming field BOSSes have returned to their homes after
            # the visual tour before the fight harness locates them.
            await wait_field_boss_homes(container, content, 25.0)
            t0 = time.monotonic()
            report["bosses"] = await scenario_bosses(args, server, container, content, database_url, output)
            report["scenarios"]["bosses"] = {"seconds": round(time.monotonic() - t0, 2)}
            print(f"[first-continent-check] bosses PASS ({report['scenarios']['bosses']['seconds']}s)", flush=True)
        logs = await server.logs()
        require("panic:" not in logs and "fatal error:" not in logs, "server log contains a panic")
        exit_code = await server.stop()
        require(exit_code == 0 and "world shutdown completed" in await server.logs(),
                "server did not shut down cleanly")
        report["environment"] = {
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
            "seconds": round(time.monotonic() - started, 2),
        }
        report["screenshots"] = {
            "smoke": [str(output / "smoke" / "shots" / f"{name}.png") for name in SMOKE_SHOTS],
            "tour": [shot["image"] for shot in report.get("tour", {}).get("shots", [])],
        }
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
    parser.add_argument("--probe", required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--scenarios", default="fresh,portals,smoke,tour,bosses")
    args = parser.parse_args()
    args.godot = shutil.which(args.godot) or args.godot
    args.content = str(Path(args.content).resolve())
    args.probe = shutil.which(args.probe) or str(Path(args.probe).resolve())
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
        print(f"PASS First Continent check: {args.output / 'result.json'}")
        return report
    except (OSError, RuntimeError, ScenarioError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        print(f"FAIL First Continent check: {error}", file=sys.stderr)
        sys.exit(1)
    finally:
        if container is not None:
            subprocess.run(["docker", "stop", "--time", "2", container],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


if __name__ == "__main__":
    main()
