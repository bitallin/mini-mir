"""Compile live design data, run the Go benchmark and export an offline report."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from jsonschema import Draft202012Validator

ROOT = Path(__file__).resolve().parents[2]
CONTENT = ROOT / "content"
SCHEMA = ROOT / "shared/schemas"
sys.path.insert(0, str(ROOT / "tools/content_pipeline"))
import build_maps as compiler

read = compiler.read_json


def records(folder, key="id"):
    result = {}
    for path in sorted((CONTENT / folder).glob("*.json")):
        obj = read(path)
        if obj[key] in result:
            raise ValueError(f"{path}: duplicate {obj[key]}")
        result[obj[key]] = obj
    return result


def validate(cfg):
    required = ["continent", "runs", "seed", "route", "boss_claim_probability", "seconds_between_kills",
                "seconds_per_transfer", "xp_multiplier", "monster_hp_multiplier"]
    Draft202012Validator({
        "type": "object", "required": required, "additionalProperties": False, "properties": {
            "continent": {"type": "string", "minLength": 1},
            "drop_weights": {"type": "object", "additionalProperties": {
                "type": "object", "additionalProperties": {
                    "type": "object", "additionalProperties": {
                        "type": "integer", "minimum": 0, "maximum": 100}}}},
            "item_stats": {"type": "object", "additionalProperties": {
                "type": "object", "additionalProperties": False,
                "properties": {k: {"type": "integer", "minimum": 0, "maximum": 10000}
                               for k in ("attack_bonus", "defense_bonus", "max_hp_bonus")}}},
            "runs": {"type": "integer", "minimum": 1, "maximum": 10000},
            "seed": {"type": "integer", "minimum": 0, "maximum": 2**31-1},
            "route": {"type": "array", "minItems": 1, "items": {
                "type": "array", "minItems": 2, "maxItems": 2, "items": {"type": "string"}}},
            "boss_claim_probability": {"type": "number", "minimum": 0, "maximum": 1},
            **{k: {"type": "number", "minimum": 0, "maximum": 86400}
               for k in ("seconds_between_kills", "seconds_per_transfer")},
            **{k: {"type": "number", "exclusiveMinimum": 0, "maximum": 100}
               for k in ("xp_multiplier", "monster_hp_multiplier")},
        }}).validate(cfg)
    json.dumps(cfg, allow_nan=False)


def update_weights(profile, edits):
    for monster, changes in edits.items():
        reward = profile["monsters"][monster]
        weights = {d["item"]: d["weight"] for d in reward["drops"]}
        for item, value in changes.items():
            if item not in profile["items"] or (value == 0 and item not in weights):
                raise ValueError(f"Unknown drop {item} for {monster}")
            weights[item] = value
        if sum(weights.values()) > 100:
            raise ValueError(f"{monster}: drop weights exceed 100")
        reward["drops"] = [{"item": k, "weight": w} for k, w in weights.items() if w]


def compile_input(cfg, *, world=False):
    validate(cfg)
    atlas = read(CONTENT / "atlas/atlas.json")["maps"]
    maps = records("maps")
    skills = compiler.load_skill_content(SCHEMA, CONTENT / "skills")
    combat_view, combat, monsters = compiler.load_combat_content(
        SCHEMA, CONTENT / "monsters", CONTENT / "combat", None, None, maps, skills, check_assets=False, include_embermoon=False)
    for monster in monsters.values():
        stats = monster["stats"]
        stats["max_hp"] = max(1, round(stats["max_hp"] * cfg["monster_hp_multiplier"]))
    growth_view, profiles = compiler.load_growth_content(
        SCHEMA, CONTENT / "items", CONTENT / "growth", None, None, maps, combat,
        monsters, CONTENT / "affixes", check_assets=False, include_embermoon=False)
    _, character = compiler.load_character_content(
        SCHEMA, CONTENT / "character", skills,
        records("quests"))

    route = dict(cfg["route"])
    groups = {atlas[m]["group"] for m in route}
    levels = [atlas[m]["recommended_level"][0] for m in route]
    if len(route) != len(cfg["route"]) or levels[0] != 1 or levels != sorted(set(levels)):
        raise ValueError("Route must start at level 1 with strictly increasing recommended levels")
    stages = []
    for key, meta in atlas.items():
        if meta["continent"] != cfg["continent"] or meta["group"] not in groups:
            continue
        growth = profiles[key]
        update_weights(growth, cfg.get("drop_weights", {}).get(key, {}))
        for item, changes in cfg.get("item_stats", {}).items():
            if not growth["items"][item].get("slot"):
                raise ValueError(f"{item} is not equipment")
            growth["items"][item].update(changes)
        spawned = {spawn["monster"] for spawn in combat[key]["spawns"]}
        if spawned != set(growth["monsters"]):
            raise ValueError(f"{key}: spawn and reward lists disagree")
        for reward in growth["monsters"].values():
            reward["xp"] = max(1, round(reward["xp"] * cfg["xp_multiplier"]))
        if key in route:
            target = combat[key]["monsters"][route[key]]
            if target.get("boss"):
                raise ValueError("Journey requires non-boss targets")
        stages.append(dict(Map=key, Target=route.get(key, ""), Level=meta["recommended_level"][0],
                           Player=combat[key]["player"], Growth=growth, Monsters=combat[key]["monsters"]))
    stages.sort(key=lambda s: (s["Level"], s["Map"]))
    if not (route.keys() | cfg.get("drop_weights", {}).keys()) <= {s["Map"] for s in stages}:
        raise ValueError("Route includes a map outside the continent")
    for stage in stages:
        for field in ("max_level", "xp_to_next", "base_attack", "attack_per_level",
                      "base_max_hp", "max_hp_per_level", "starter_item"):
            if stage["Growth"]["player"][field] != stages[0]["Growth"]["player"][field]:
                raise ValueError(f"{stage['Map']} inconsistent player rule: {field}")
    if world:
        npc_view, _, npcs, quests = compiler.load_npc_quest_content(
            SCHEMA, CONTENT / "npcs", CONTENT / "quests", None, None, maps, combat, monsters, check_assets=False)
        portal_view, portals = compiler.load_portal_content(SCHEMA, CONTENT / "portals", maps)
        _, travel = compiler.load_atlas_content(SCHEMA, CONTENT / "atlas", maps, maps, npc_view,
                                                portal_view, portals, combat_view, growth_view)
        layouts = {key: dict(bounds_m=m["bounds_m"], interest_radius_m=m["interest_radius_m"],
                             spawn_xz_m=m["spawn_xz_m"], layout_kind=m.get("layout", {}).get("kind", "legacy"))
                   for key, m in maps.items()}
        bundle = dict(schema_version=1, maps=layouts, combat=combat, growth=profiles, character=character,
                      npcs=npcs, quests=quests, portals=portals, atlas=travel)
        bundle["content_version"] = hashlib.sha256(compiler.json_bytes(bundle)).hexdigest()
        return bundle, [s["Map"] for s in stages]
    return dict(Character=character, Stages=stages, Runs=cfg["runs"], Seed=cfg["seed"],
                Gap=cfg["seconds_between_kills"], Transfer=cfg["seconds_per_transfer"]), maps


def simulate(data, go):
    with tempfile.TemporaryDirectory() as directory:
        path = Path(directory) / "balance.json"
        path.write_bytes(data)
        subprocess.run([go, "test", "-count=1", "-run", "^TestBalanceSimulation$", "."],
                       cwd=ROOT / "apps/server", env={**os.environ, "BALANCE_INPUT": str(path)}, check=True)
        return read(Path(str(path) + ".result"))


def attempts(p, q):
    if p == 0:
        return None
    return 1 if p == 1 else math.ceil(math.log1p(-q) / math.log1p(-p))


def summarize(cfg, data, maps, result):
    stages = {s["Map"]: s for s in data["Stages"]}
    base = data["Stages"][0]["Growth"]
    items = base["items"]
    available = set()
    loot, fights, sets, journey = [], [], [], []
    for f in sorted(result["Fights"], key=lambda f: (f["Level"], f["Map"], f["Monster"])):
        key, mid = f["Map"], f["Monster"]
        s = stages[key]
        m = s["Monsters"][mid]
        reward = s["Growth"]["monsters"][mid]
        label = [maps[key]["display_name"], m["display_name"]]
        fights.append([*label, f["Level"], m["stats"]["max_hp"], reward["xp"], f["Hits"],
                       round(f["Seconds"], 2), f["Incoming"], f["HitsToDie"]])
        for drop in reward["drops"]:
            item = items[drop["item"]]
            available.add(drop["item"])
            p = drop["weight"] / 100
            claim = cfg["boss_claim_probability"] if m.get("boss") else 1
            loot.append([*label, item["display_name"], item.get("level_req", "-"), drop["weight"],
                         round(100*p*claim, 5), attempts(p*claim, .5), attempts(p*claim, .9),
                         drop["item"]])
    for key, family in base["sets"].items():
        members = {k for k, item in items.items() if item.get("set_id") == key}
        missing = sorted(members - available)
        sets.append([family["display_name"], len(members), len(members & available),
                     max(b["pieces"] for b in family["bonuses"]),
                     "、".join(items[k]["display_name"] for k in missing) or "—"])
    groups = {}
    for point in result["Points"]:
        groups.setdefault((point["Level"], point["Policy"]), []).append(point)
    for (level, policy), points in sorted(groups.items()):
        def percentile(field, q=.5):
            return sorted(p[field] for p in points)[math.ceil(q*len(points))-1]
        journey.append([level, "沿途换装" if policy == "equip" else "初始武器",
                        *[round(percentile("Seconds", q)/60, 2) for q in (.1, .5, .9)],
                        *[percentile(k) for k in ("Kills", "Drops", "Changes", "Attack", "EHP")]])
    return dict(journey=journey, fights=fights, loot=loot, sets=sets)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--config", type=Path, default=Path(__file__).with_name("embermoon.json"))
    parser.add_argument("--experiment", type=Path, help="Top-level scenario overrides")
    parser.add_argument("--out", type=Path, default=ROOT / "build/balance")
    parser.add_argument("--go", default="go")
    args = parser.parse_args()
    cfg = read(args.config)
    if args.experiment:
        cfg.update(read(args.experiment))
    data, maps = compile_input(cfg)
    payload = json.dumps(data, sort_keys=True, allow_nan=False).encode()
    result = simulate(payload, args.go)
    tables = summarize(cfg, data, maps, result)
    report = dict(config=cfg, fingerprint=hashlib.sha256(payload + json.dumps(cfg, sort_keys=True).encode()).hexdigest(),
                  tick_seconds=result["TickSeconds"], tables=tables, runs=result["Points"])
    args.out.mkdir(parents=True, exist_ok=True)
    encoded = json.dumps(report, ensure_ascii=False, allow_nan=False)
    (args.out / "report.json").write_text(encoded, encoding="utf-8")
    template = Path(__file__).with_name("report.html").read_text(encoding="utf-8")
    summary = json.dumps({k: v for k, v in report.items() if k != "runs"}, ensure_ascii=False)
    html = template.replace("__REPORT__", summary.replace("<", r"\u003c"))
    (args.out / "index.html").write_text(html, encoding="utf-8")
    for row in tables["journey"][-2:]:
        print(f"{row[1]} Lv.{row[0]}  P50 {row[3]} 分钟 / {row[5]} 击杀 / {row[7]} 换装")
    for name, _, count, threshold, missing in tables["sets"]:
        if count < threshold:
            print(f"警告 {name} 常规掉落只有 {count}/{threshold} 种，缺少 {missing}")
    print(args.out / "index.html")


if __name__ == "__main__":
    main()
