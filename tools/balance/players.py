"""Run the server's fixed-step world without sockets, assets or a database."""
import argparse
import hashlib
import json
import os
from pathlib import Path
from statistics import median
import subprocess
import tempfile

import run

HERE = Path(__file__).resolve().parent
NAMES = {"auto": "自动战斗", "assisted": "半自动", "manual": "手动操作"}


def validate_world(cfg, world):
    def check(condition, label):
        if not condition:
            raise ValueError(f"Invalid player scenario: {label}")

    def positive(n):
        return type(n) is int and n > 0

    for key in ("Runs", "LimitMinutes", "StallMinutes"):
        check(positive(cfg[key]), key)
    check(cfg["Runs"] <= 1000 and cfg["LimitMinutes"] <= 7 * 1440, "run budget")
    profiles = cfg["Profiles"]
    check(profiles and len({p["Name"] for p in profiles}) == len(profiles), "duplicate or empty profiles")
    for p in profiles:
        check(p["Name"] in NAMES and positive(p["DecisionTicks"]) and positive(p["ReviewSeconds"])
              and type(p["PotionPercent"]) is int and 0 <= p["PotionPercent"] <= 100, p)
    check(all(positive(cfg["Core"][k]) for k in ("SetPieces", "WeaponTier")), "core milestones")
    check(cfg["Targets"]["LevelHours"] > 0, "level target")
    for key in ("CoreHours", "ManualRatio"):
        lo, hi = cfg["Targets"][key]
        check(0 < lo <= hi, key)
    home = cfg["Home"]
    npcs = {n["id"]: n for n in world["npcs"][home]}
    check(npcs[cfg["Supply"]]["service"] == "supply", "supply NPC")
    quests = {q["id"]: q for q in world["quests"][home]}
    chain = npcs[cfg["Guide"]]["quests"]
    check(len(chain) == len(cfg["Destinations"]) == len(cfg["Training"]) > 0, "quest route length")
    for quest, dest, training in zip(chain, cfg["Destinations"], cfg["Training"], strict=True):
        check(dest in cfg["Maps"] and training in cfg["Maps"], dest)
        check(world["combat"][training]["spawns"], training)
        monsters = {s["monster"] for s in world["combat"][dest]["spawns"]}
        check(all(obj["monster"] in monsters for obj in quests[quest]["objectives"]), quest)
    char = world["character"]
    bar = cfg["Quickbar"]
    check(len(bar) <= char["rules"]["quickbar_slots"] and len(set(bar)) == len(bar), "quickbar")
    check(set(cfg["Skills"]) <= char["skills"].keys(), "skills")
    check(set(cfg["Talents"]) <= char["talents"]["nodes"].keys(), "talents")
    check(all(s in cfg["Skills"] and char["skills"][s]["kind"] == "active" for s in bar), "active skills")


def execute(world, cfg, go="go", parallel=6):
    validate_world(cfg, world)
    return server_test(world, cfg, go, parallel, "TestVirtualPlayers", "VIRTUAL_WORLD")


def server_test(world, cfg, go, parallel, test, variable):
    with tempfile.TemporaryDirectory() as directory:
        path = Path(directory) / "world"
        path.write_bytes(run.compiler.json_bytes(world))
        path.with_suffix(".cfg").write_bytes(run.compiler.json_bytes(cfg))
        subprocess.run([go, "test", "-count=1", "-timeout=0", "-parallel", str(parallel),
                        "-run", f"^{test}$", "."], cwd=run.ROOT / "apps/server",
                       env={**os.environ, variable: str(path)}, check=True)
        return run.read(path.with_suffix(".result"))


def band(values):
    return {"n": len(values), "min": min(values), "median": median(values),
            "max": max(values)} if values else {"n": 0, "min": None, "median": None, "max": None}


def summarize(samples):
    by_profile = {}
    for row in samples:
        by_profile.setdefault(row["Profile"], {})[row["Seed"]] = row
    stats = {}
    for name, group in by_profile.items():
        rows = list(group.values())
        stats[name] = dict(total=len(rows), complete=sum(r["Stop"] == "complete" for r in rows))
        for key in ("LevelSeconds", "CoreSeconds", "StorySeconds", "FirstPickupSeconds"):
            stats[name][key] = band([r[key] for r in rows if r[key] > 0])
        for key in ("Deaths", "Kills", "Changes", "Potions"):
            stats[name][key] = band([r[key] for r in rows])
    auto, manual = by_profile.get("auto", {}), by_profile.get("manual", {})
    paired = {}
    for key in ("LevelSeconds", "CoreSeconds", "StorySeconds"):
        paired[key] = band([auto[s][key] / manual[s][key] for s in sorted(auto.keys() & manual.keys())
                            if auto[s][key] > 0 and manual[s][key] > 0])
    return {"profiles": stats, "paired": paired}


def write_report(out, world, cfg, samples, scenario):
    labels = {key: m["display_name"] for key, m in run.records("maps").items()}
    for folder in ("items", "skills", "monsters"):
        labels.update({key: m["display_name"] for key, m in run.records(folder).items()})
    labels.update({key: m["title"] for key, m in run.records("quests").items()})
    labels.update(NAMES)
    fingerprint = hashlib.sha256(run.compiler.json_bytes([world["content_version"], cfg])).hexdigest()
    report = dict(config=cfg, scenario=scenario, content=world["content_version"], fingerprint=fingerprint,
                  labels=labels, samples=samples, summary=summarize(samples))
    encoded = json.dumps(report, ensure_ascii=False, allow_nan=False)
    out.mkdir(parents=True, exist_ok=True)
    (out / "report.json").write_text(encoded, encoding="utf-8")
    template = (HERE / "players.html").read_text(encoding="utf-8")
    (out / "index.html").write_text(template.replace("__REPORT__", encoded.replace("<", r"\u003c")),
                                    encoding="utf-8")
    for key, info in report["summary"]["profiles"].items():
        print(f"{labels[key]}  完成 {info['complete']}/{info['total']}  满级/主线/核心装备中位分钟",
              *[round(info[f]["median"]/60, 2) if info[f]["n"] else "—"
                for f in ("LevelSeconds", "StorySeconds", "CoreSeconds")])
    print(out / "index.html")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--players", type=Path, default=HERE / "players.json")
    parser.add_argument("--config", type=Path, default=HERE / "embermoon.json")
    parser.add_argument("--experiment", type=Path)
    parser.add_argument("--out", type=Path, default=run.ROOT / "build/balance/players")
    parser.add_argument("--go", default="go")
    parser.add_argument("--parallel", type=int, default=6)
    parser.add_argument("--runs", type=int)
    args = parser.parse_args()
    cfg, scenario = run.read(args.players), run.read(args.config)
    if args.experiment:
        changes = run.read(args.experiment)
        # The world owns timing, boss claims, simulation size and the campaign route.
        unsupported = changes.keys() - {"seed", "monster_hp_multiplier", "xp_multiplier", "drop_weights", "item_stats"}
        if unsupported:
            parser.error(f"Unsupported virtual-world overrides: {sorted(unsupported)}")
        scenario.update(changes)
    if args.runs is not None:
        cfg["Runs"] = args.runs
    world, maps = run.compile_input(scenario, world=True)
    cfg.update(Maps=maps + [cfg["Home"]], Seed=scenario["seed"])
    samples = execute(world, cfg, args.go, args.parallel)
    write_report(args.out, world, cfg, samples, scenario)


if __name__ == "__main__":
    main()
