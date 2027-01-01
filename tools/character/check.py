"""
Character panel end-to-end acceptance check against real Go, PostgreSQL and
Godot.

Flow:
1. Boot a temporary PostgreSQL 16 container and the compiled Go world server.
2. Launch the shipped Godot client (`character_smoke.gd --phase=initial`):
   register, enter Embermoon City, claim Quartermaster Bran's supply kit, open
   the character panel, verify Paper Doll compare/equip/unequip and live stats
   and exterior, salvage spare gear, use Night Tome to reach level 2, learn and
   upgrade skills, configure the quickbar, travel to the wilds for real combat
   (buff + damage skill, mana/cooldown, lingering buff, level 3 title unlock),
   return for healer buff, guild join, PK toggle, title/fashion/artifact/talent
   pages, stats breakdown pages and capture every tab plus frame metrics.
3. Stop the server gracefully, assert the PostgreSQL progress JSONB (skills,
   quickbar, titles, talents, fashion, guild, PK, artifact, currencies,
   equipment, bag) and restart the server.
4. Launch the client again (`--phase=resume`) to prove every tab restores from
   persisted state, plus a low-quality (`--quality=low`) pass and screenshots.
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


INITIAL_SHOTS = [
    "00_city_start",
    "01_supply_dialogue",
    "02_equipment_panel",
    "03_equipment_compare",
    "04_equipment_equipped",
    "05_equipment_after_salvage",
    "06_skills_initial",
    "07_skill_iron_vow_detail",
    "08_skill_iron_vow_learned",
    "09_skills_configured",
    "10_world_equipped",
    "11_wilds_skills_combat",
    "12_wilds_after_combat",
    "13_status_buff_guild_pk",
    "14_title_equipped",
    "15_title_locked_denial",
    "16_fashion_applied",
    "17_artifact_equipped",
    "18_stats_base",
    "19_stats_damage_reduction",
    "20_stats_elements",
    "21_talents_learned",
    "22_talent_reset_confirm",
    "23_talents_final",
    "24_skills_final",
    "25_status_final",
    "26_world_final",
]
RESUME_SHOTS = [
    "30_resumed_world",
    "31_resumed_equipment",
    "32_resumed_status",
    "33_resumed_stats",
    "34_resumed_skills",
    "35_resumed_talents",
    "36_resumed_titles",
    "37_resumed_fashion",
    "38_resumed_artifact",
    "39_resumed_world_closed",
]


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
    username = f"char_{suffix}"
    password = "nightfall1"
    character = f"星守{suffix[:4]}"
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
                                     "res://tests/character_smoke.gd", 320)
    initial_notes = initial_result.get("notes", {})
    for name in INITIAL_SHOTS:
        image = shots_dir / f"{name}.png"
        require(image.is_file() and image.stat().st_size > 4096, f"initial screenshot missing/tiny: {name}")
    initial = initial_notes.get("initial", {})
    fresh = initial.get("fresh", {})
    require(int(fresh.get("level", 0)) == 1 and int(fresh.get("max_mp", 0)) == 60,
            f"fresh growth evidence mismatch: {fresh}")
    require(fresh.get("skills") == {"skill.flame_wheel": 1}, f"fresh skills mismatch: {fresh.get('skills')}")
    require(fresh.get("quickbar", [])[:2] == ["skill.flame_wheel", ""],
            f"fresh quickbar mismatch: {fresh.get('quickbar')}")
    require(fresh.get("titles") == ["title.night_watch"] and fresh.get("title") == "title.night_watch",
            f"fresh titles mismatch: {fresh.get('titles')} {fresh.get('title')}")
    require(fresh.get("fashion_show") is True, "fresh fashion_show should be true")
    require(fresh.get("pk_mode") == "peace", f"fresh pk mode mismatch: {fresh.get('pk_mode')}")
    require(initial.get("supply", {}).get("reason") == "supplied", "supply event missing")
    equip = initial.get("equip", {})
    require(equip.get("slot") == "armor" and equip.get("item") == "item.ashhide_vest",
            f"equip event mismatch: {equip}")
    reequip = initial.get("reequip", {})
    require(reequip.get("slot") == "armor" and reequip.get("item") == "item.ashhide_vest",
            f"re-equip event mismatch: {reequip}")
    unequip = initial.get("unequip", {})
    require(unequip.get("slot") == "armor" and unequip.get("item") == "item.ashhide_vest",
            f"unequip event mismatch: {unequip}")
    compare = initial.get("compare", {})
    require(compare.get("equipped_slot") == "", f"compare evidence mismatch: {compare}")
    salvage = initial.get("salvage", {})
    require(int(salvage.get("count", 0)) == 9 and int(salvage.get("gold", 0)) == 144
            and int(salvage.get("moon_essence", 0)) == 2,
            f"salvage event mismatch: {salvage}")
    tome = initial.get("tome", {})
    require(tome.get("item") == "item.night_tome" and int(tome.get("amount", 0)) == 120,
            f"tome use mismatch: {tome}")
    unlock = initial.get("artifact_unlock", {})
    require(unlock.get("reason") == "unlocked" and unlock.get("artifact") == "artifact.moon_heart",
            f"artifact unlock missing: {unlock}")
    require(initial.get("learn", {}).get("skill") == "skill.iron_vow"
            and int(initial.get("learn", {}).get("points", -1)) == 1
            and int(initial.get("learn", {}).get("gold", 0)) == 30,
            f"learn skill event mismatch: {initial.get('learn')}")
    require(initial.get("upgrade", {}).get("skill") == "skill.flame_wheel"
            and int(initial.get("upgrade", {}).get("level", 0)) == 2
            and int(initial.get("upgrade", {}).get("gold", 0)) == 30,
            f"upgrade skill event mismatch: {initial.get('upgrade')}")
    assign = initial.get("assign", {})
    require(assign.get("slot") == "1" and assign.get("skill") == "skill.iron_vow"
            and assign.get("reason") == "assigned",
            f"assign skill event mismatch: {assign}")
    require(initial.get("iron_swing", {}).get("skill") == "skill.iron_vow",
            f"iron_vow swing missing: {initial.get('iron_swing')}")
    require(initial.get("iron_buff", {}).get("buff") == "buff.iron_vow"
            and int(initial.get("iron_buff", {}).get("duration_ticks", 0)) == 200,
            f"iron_vow buff mismatch: {initial.get('iron_buff')}")
    flame_swing = initial.get("flame_swing", {})
    require(flame_swing.get("skill") == "skill.flame_wheel" and int(flame_swing.get("amount", 0)) == 112,
            f"flame_wheel swing mismatch: {flame_swing}")
    require(int(initial.get("flame_hit", {}).get("amount", 0)) > 0,
            f"flame_wheel hit missing: {initial.get('flame_hit')}")
    require(initial.get("ember_buff", {}).get("buff") == "buff.ember_afterglow"
            and int(initial.get("ember_buff", {}).get("duration_ticks", 0)) == 120,
            f"ember afterglow buff mismatch: {initial.get('ember_buff')}")
    require(initial.get("cooldown_denial", {}).get("reason") == "cooldown",
            f"cooldown denial missing: {initial.get('cooldown_denial')}")
    require(initial.get("guild_denial", {}).get("reason") == "not_in_safe_zone",
            f"guild safe-zone denial missing: {initial.get('guild_denial')}")
    require(len(initial.get("deaths", [])) >= 2, f"combat deaths mismatch: {initial.get('deaths')}")
    require(initial.get("title_unlock", {}).get("title") == "title.ash_road_walker"
            and initial.get("title_unlock", {}).get("reason") == "unlocked",
            f"title unlock missing: {initial.get('title_unlock')}")
    require(initial.get("heal", {}).get("reason") == "healed", f"heal talk mismatch: {initial.get('heal')}")
    require(initial.get("moon_buff", {}).get("buff") == "buff.moon_blessing"
            and int(initial.get("moon_buff", {}).get("duration_ticks", 0)) == 600,
            f"moon blessing missing: {initial.get('moon_buff')}")
    guild = initial.get("guild", {})
    require(guild.get("guild") == "guild.nightwatch" and guild.get("reason") == "joined",
            f"guild join mismatch: {guild}")
    pk = initial.get("pk", {})
    require(pk.get("mode") == "free" and pk.get("reason") == "free", f"pk toggle mismatch: {pk}")
    title = initial.get("title", {})
    require(title.get("title") == "title.ash_road_walker" and title.get("reason") == "selected",
            f"title select mismatch: {title}")
    require(initial.get("locked_title_denial", {}).get("reason") == "title_locked",
            f"locked title denial missing: {initial.get('locked_title_denial')}")
    fashion = initial.get("fashion", {})
    require(fashion.get("slot") == "armor" and fashion.get("item") == "item.ashhide_vest"
            and fashion.get("reason") == "applied",
            f"fashion apply mismatch: {fashion}")
    require(initial.get("fashion_hide", {}).get("enabled") is False
            and initial.get("fashion_show", {}).get("enabled") is True,
            f"fashion_show events mismatch: {initial.get('fashion_hide')} {initial.get('fashion_show')}")
    artifact = initial.get("artifact", {})
    require(artifact.get("artifact") == "artifact.moon_heart" and artifact.get("reason") == "equipped",
            f"artifact equip mismatch: {artifact}")
    talent = initial.get("talent", {})
    require(talent.get("talent") == "talent.keen_edge" and int(talent.get("rank", 0)) == 1
            and talent.get("reason") == "learned",
            f"talent learn mismatch: {talent}")
    reset = initial.get("talent_reset", {})
    require(reset.get("reason") == "reset" and int(reset.get("gold", 0)) == 80
            and int(reset.get("points", -1)) == 3,
            f"talent reset mismatch: {reset}")
    relearn = initial.get("talent_relearn", {})
    require(relearn.get("talent") == "talent.keen_edge" and int(relearn.get("rank", 0)) == 1
            and int(relearn.get("points", -1)) == 2,
            f"talent relearn mismatch: {relearn}")
    final = initial.get("final_growth", {})
    require(int(final.get("level", 0)) == 3 and int(final.get("xp", -1)) == 8,
            f"final level/xp mismatch: {final.get('level')} {final.get('xp')}")
    require(final.get("skills") == {"skill.flame_wheel": 2, "skill.iron_vow": 1},
            f"final skills mismatch: {final.get('skills')}")
    require(int(final.get("skill_points", -1)) == 1, f"final skill points mismatch: {final.get('skill_points')}")
    require(final.get("quickbar") == ["skill.flame_wheel", "skill.iron_vow", "", ""],
            f"final quickbar mismatch: {final.get('quickbar')}")
    require(final.get("currencies") == {"gold": 4, "moon_essence": 2},
            f"final currencies mismatch: {final.get('currencies')}")
    require(final.get("title") == "title.ash_road_walker" and "title.ash_road_walker" in final.get("titles", []),
            f"final title mismatch: {final.get('title')} {final.get('titles')}")
    require(final.get("talents") == {"talent.keen_edge": 1}, f"final talents mismatch: {final.get('talents')}")
    require(final.get("talent_points") == 2 and final.get("talent_points_total") == 3,
            f"final talent points mismatch: {final.get('talent_points')} {final.get('talent_points_total')}")
    require(final.get("fashion") == {"armor": "item.ashhide_vest"} and final.get("fashion_show") is True,
            f"final fashion mismatch: {final.get('fashion')} {final.get('fashion_show')}")
    require(final.get("guild") == "guild.nightwatch" and final.get("pk_mode") == "free",
            f"final guild/pk mismatch: {final.get('guild')} {final.get('pk_mode')}")
    require(final.get("artifact") == "artifact.moon_heart", f"final artifact mismatch: {final.get('artifact')}")
    require(final.get("appearance", {}).get("armor") == "item.ashhide_vest",
            f"final appearance mismatch: {final.get('appearance')}")
    require(len(initial.get("bag", [])) == 6, f"final bag entry count mismatch: {len(initial.get('bag', []))}")
    require("asset.gear_ash_vest" in str(initial.get("world_gear_signature", "")),
            "final world exterior missing armor")
    require(int(initial.get("preview_gear_count", 0)) >= 1, "final preview missing armor")
    panel_frames = initial_notes.get("panel_frames", {})
    world_frames = initial.get("world_frames", {})
    require(int(panel_frames.get("count", 0)) > 0 and int(panel_frames.get("peak_draw_calls", 0)) > 0,
            f"panel frame metrics missing: {panel_frames}")
    require(int(world_frames.get("count", 0)) > 0 and int(world_frames.get("peak_draw_calls", 0)) > 0,
            f"world frame metrics missing: {world_frames}")
    audio = initial.get("audio", {})
    require(audio.get("ready") and audio.get("enhance") and audio.get("levelup") and audio.get("tap"),
            f"audio feedback evidence incomplete: {audio}")
    renderer = initial_result.get("renderer", {})
    require(renderer.get("method") == "gl_compatibility", f"unexpected renderer: {renderer}")
    print(f"[character] initial run PASS ({time.monotonic() - t0:.1f}s, "
          f"panel p95 {panel_frames.get('p95_ms')}ms, peak {panel_frames.get('peak_draw_calls')} draw calls)",
          flush=True)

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
    require(int(progress.get("level", 0)) == 3 and int(progress.get("xp", -1)) == 8,
            f"persisted level/xp mismatch: {progress.get('level')} {progress.get('xp')}")
    require(progress.get("skills") == {"skill.flame_wheel": 2, "skill.iron_vow": 1},
            f"persisted skills mismatch: {progress.get('skills')}")
    require(int(progress.get("skill_points", -1)) == 1,
            f"persisted skill_points mismatch: {progress.get('skill_points')}")
    require(progress.get("quickbar") == ["skill.flame_wheel", "skill.iron_vow", "", ""],
            f"persisted quickbar mismatch: {progress.get('quickbar')}")
    require(progress.get("title") == "title.ash_road_walker"
            and set(progress.get("titles", [])) == {"title.night_watch", "title.ash_road_walker"},
            f"persisted titles mismatch: {progress.get('title')} {progress.get('titles')}")
    require(progress.get("talents") == {"talent.keen_edge": 1},
            f"persisted talents mismatch: {progress.get('talents')}")
    require(progress.get("fashion") == {"armor": "item.ashhide_vest"} and progress.get("fashion_show") is True,
            f"persisted fashion mismatch: {progress.get('fashion')} {progress.get('fashion_show')}")
    require(progress.get("guild") == "guild.nightwatch", f"persisted guild mismatch: {progress.get('guild')}")
    require(progress.get("pk_mode") == "free" and int(progress.get("pk_value", 0)) == 0,
            f"persisted pk mismatch: {progress.get('pk_mode')} {progress.get('pk_value')}")
    require(progress.get("artifact") == "artifact.moon_heart",
            f"persisted artifact mismatch: {progress.get('artifact')}")
    require(progress.get("currencies") == {"gold": 4, "moon_essence": 2},
            f"persisted currencies mismatch: {progress.get('currencies')}")
    require(progress.get("equipment") == {"weapon": "starter", "armor": "kit.1"},
            f"persisted equipment mismatch: {progress.get('equipment')}")
    require(progress.get("supply_kit_granted") is True, "supply_kit_granted not persisted")
    persisted_bag = progress.get("bag", [])
    require(len(persisted_bag) == 6, f"persisted bag entry count mismatch: {len(persisted_bag)}")
    persisted_by_item = {}
    for entry_item in persisted_bag:
        persisted_by_item.setdefault(entry_item.get("item"), []).append(entry_item)
    require("item.night_tome" not in persisted_by_item, "used night tome persisted")
    require("kit.1" in [entry_item.get("id") for entry_item in persisted_bag], "kept armor missing in persisted bag")
    for gone in ["kit.7", "kit.10"]:
        require(gone not in [entry_item.get("id") for entry_item in persisted_bag], f"salvaged {gone} persisted")
    require(int(persisted_by_item.get("item.ember_dust", [{}])[0].get("count", 0)) == 16,
            f"persisted dust count mismatch: {persisted_by_item.get('item.ember_dust')}")
    require(int(persisted_by_item.get("item.moon_shard", [{}])[0].get("count", 0)) == 2,
            f"persisted moon shard count mismatch: {persisted_by_item.get('item.moon_shard')}")
    print("[character] PostgreSQL persistence PASS", flush=True)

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
                                    "res://tests/character_smoke.gd", 200)
    for name in RESUME_SHOTS:
        image = shots_dir / f"{name}.png"
        require(image.is_file() and image.stat().st_size > 4096, f"resume screenshot missing/tiny: {name}")
    resume_notes = resume_result.get("notes", {})
    resume = resume_notes.get("resume", {})
    rgrowth = resume.get("growth", {})
    require(int(rgrowth.get("level", 0)) == 3 and int(rgrowth.get("xp", -1)) == 8,
            f"resumed level/xp mismatch: {rgrowth.get('level')} {rgrowth.get('xp')}")
    require(rgrowth.get("skills") == {"skill.flame_wheel": 2, "skill.iron_vow": 1},
            f"resumed skills mismatch: {rgrowth.get('skills')}")
    require(rgrowth.get("quickbar") == ["skill.flame_wheel", "skill.iron_vow", "", ""],
            f"resumed quickbar mismatch: {rgrowth.get('quickbar')}")
    require(rgrowth.get("title") == "title.ash_road_walker", "resumed title mismatch")
    require(rgrowth.get("talents") == {"talent.keen_edge": 1}, "resumed talents mismatch")
    require(rgrowth.get("fashion") == {"armor": "item.ashhide_vest"} and rgrowth.get("fashion_show") is True,
            "resumed fashion mismatch")
    require(rgrowth.get("guild") == "guild.nightwatch" and rgrowth.get("pk_mode") == "free",
            "resumed guild/pk mismatch")
    require(rgrowth.get("artifact") == "artifact.moon_heart", "resumed artifact mismatch")
    require(rgrowth.get("currencies") == {"gold": 4, "moon_essence": 2}, "resumed currencies mismatch")
    require(resume.get("equipment") == {"weapon": "starter", "armor": "kit.1"},
            f"resumed equipment mismatch: {resume.get('equipment')}")
    require(len(resume.get("bag", [])) == 6, f"resumed bag count mismatch: {len(resume.get('bag', []))}")
    require("asset.gear_ash_vest" in str(resume.get("world_gear_signature", "")),
            "resumed world exterior missing armor")
    require(int(resume.get("preview_gear_count", 0)) >= 1, "resumed preview missing armor")
    require(int(resume.get("frames", {}).get("peak_draw_calls", 0)) > 0, "resumed frame metrics missing")
    print(f"[character] resume persistence PASS ({time.monotonic() - t1:.1f}s)", flush=True)

    low_extra = common_args + [
        f"--dir={low_dir}",
        f"--shots-dir={low_shots_dir}",
        "--phase=resume",
        "--quality=low",
    ]
    low_result = await run_godot(args, "client-low", output, low_extra,
                                 "res://tests/character_smoke.gd", 200)
    for name in RESUME_SHOTS:
        image = low_shots_dir / f"{name}.png"
        require(image.is_file() and image.stat().st_size > 4096, f"low-quality screenshot missing/tiny: {name}")
    low_notes = low_result.get("notes", {})
    low_resume = low_notes.get("resume", {})
    require(low_resume.get("equipment") == {"weapon": "starter", "armor": "kit.1"},
            "low-quality resumed equipment mismatch")
    require(int(low_resume.get("growth", {}).get("level", 0)) == 3, "low-quality resumed level mismatch")
    require(low_resume.get("growth", {}).get("skills") == {"skill.flame_wheel": 2, "skill.iron_vow": 1},
            "low-quality resumed skills mismatch")
    print("[character] low-quality pass PASS", flush=True)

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
            "fresh": fresh,
            "salvage": salvage,
            "learn": initial.get("learn"),
            "upgrade": initial.get("upgrade"),
            "assign": initial.get("assign"),
            "flame_swing": flame_swing,
            "flame_hit": initial.get("flame_hit"),
            "iron_buff": initial.get("iron_buff"),
            "ember_buff": initial.get("ember_buff"),
            "deaths": initial.get("deaths"),
            "title_unlock": initial.get("title_unlock"),
            "guild": guild,
            "pk": pk,
            "title": title,
            "fashion": fashion,
            "artifact": artifact,
            "talent": talent,
            "talent_reset": reset,
            "talent_relearn": relearn,
            "final_growth": final,
            "world_gear_signature": initial.get("world_gear_signature"),
            "preview_gear_count": initial.get("preview_gear_count"),
            "panel_frames": panel_frames,
            "world_frames": world_frames,
            "draw_calls_by_shot": initial.get("draw_calls_by_shot"),
            "audio": audio,
            "renderer": renderer,
        },
        "resume": {
            "growth": rgrowth,
            "equipment": resume.get("equipment"),
            "bag": resume.get("bag"),
            "world_gear_signature": resume.get("world_gear_signature"),
            "preview_gear_count": resume.get("preview_gear_count"),
            "frames": resume.get("frames"),
            "renderer": resume_result.get("renderer"),
        },
        "low": {
            "growth": low_resume.get("growth"),
            "equipment": low_resume.get("equipment"),
            "frames": low_resume.get("frames"),
            "renderer": low_result.get("renderer"),
        },
        "persisted": {
            "character_id": row["character_id"],
            "map_id": row["map_id"],
            "level": progress.get("level"),
            "xp": progress.get("xp"),
            "skills": progress.get("skills"),
            "skill_points": progress.get("skill_points"),
            "quickbar": progress.get("quickbar"),
            "titles": progress.get("titles"),
            "title": progress.get("title"),
            "talents": progress.get("talents"),
            "fashion": progress.get("fashion"),
            "fashion_show": progress.get("fashion_show"),
            "guild": progress.get("guild"),
            "pk_mode": progress.get("pk_mode"),
            "artifact": progress.get("artifact"),
            "currencies": progress.get("currencies"),
            "equipment": progress.get("equipment"),
            "bag_count": len(persisted_bag),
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
        print(f"PASS character check: {args.output / 'result.json'} ({report['seconds']}s)")
        return report
    except (OSError, RuntimeError, ScenarioError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        print(f"FAIL character check: {error}", file=sys.stderr)
        sys.exit(1)
    finally:
        if container is not None:
            subprocess.run(["docker", "stop", "--time", "2", container],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


if __name__ == "__main__":
    main()
