"""Paired equipment experiments on saved virtual-player progression."""
import argparse
from collections import defaultdict
import json
import math
from pathlib import Path
from statistics import mean, median, quantiles

import players
import run

HERE = players.HERE


def sources(world, home):
    # Include optional dungeons even when the campaign skips them.
    atlas = world["atlas"]["maps"]
    result = defaultdict(set)
    for key, g in world["growth"].items():
        if atlas[key]["continent"] != atlas[home]["continent"]:
            continue
        if key == home:
            for item in [g["player"]["starter_item"], *g["player"].get("supply_kit", [])]:
                result[item].add(key)
        for spawn in world["combat"][key].get("spawns", []):
            reward = g["monsters"].get(spawn["monster"])
            if not reward:
                continue
            if g.get("first_drop"):
                result[g["first_drop"]].add(key)
            for d in reward.get("drops", []):
                if d["weight"] > 0:
                    result[d["item"]].add(key)
    return result


def prepare(world, cfg, lab):
    players.validate_world(cfg, world)
    g = world["growth"][cfg["Home"]]
    items = {i: d for i, d in g["items"].items() if d.get("slot")}
    slots = {s["key"]: s["category"] for s in g["slots"]}
    available = sources(world, cfg["Home"])
    prices = lab["Prices"]
    stats = {a["stat"] for a in g["affixes"].values()} | {"attack", "defense", "max_hp"}
    if prices.keys() != stats or any(type(v) not in (int, float) or not math.isfinite(v) or v <= 0
                                     for v in prices.values()):
        raise ValueError("Prices must cover the current equipment stats")
    for key, limit in (("Rolls", 10000), ("Seconds", 600)):
        if type(lab[key]) is not int or not 2 <= lab[key] <= limit:
            raise ValueError(key)
    for item in items.values():
        if not 1 <= item["tier"] <= len(lab["TierBudget"]) or target(lab, item) <= 0:
            raise ValueError(item["id"])
    levels = [s["Level"] for s in lab["Stages"]]
    if (not levels or any(type(v) is not int for v in levels) or levels != sorted(set(levels))
            or not 1 <= levels[0] <= levels[-1] <= g["player"]["max_level"]):
        raise ValueError("Stages must be increasing level thresholds")
    cfg["Checkpoints"] = levels
    variants = [{"Name": "base", "Kind": "原装"}]
    for kind, choices in (("单属性", {k: {k: v} for k, v in lab["Probes"].items()}),
                          ("等预算", lab["Allocations"])):
        costs = set()
        for name, values in choices.items():
            if not values or any(k not in prices or type(v) is not int or v <= 0 for k, v in values.items()):
                raise ValueError(name)
            costs.add(round(sum(prices[k] * v for k, v in values.items()), 8))
            variants.append(dict(Name=name, Kind=kind, Stats=values))
        if kind == "等预算" and len(costs) != 1:
            raise ValueError("Allocations must cost the same")
    for name in lab.get("Ablations", []):
        if name not in lab["Allocations"]:
            raise ValueError(f"Unknown allocation {name}")
        values = lab["Allocations"][name]
        if len(values) < 2:
            raise ValueError("Ablation requires at least two stats")
        for omitted in values:
            variants.append(dict(Name=f"{name}/{omitted}", Kind="拆分", Parent=name, Omitted=omitted,
                                 Stats={k: v for k, v in values.items() if k != omitted}))
    for name, gear in lab["Builds"].items():
        if not gear or any(items[i]["slot"] != slots[slot] for slot, i in gear.items()):
            raise ValueError(name)
        variants.append(dict(Name=name, Kind="构筑", Gear=gear))
    for i, item in sorted(items.items()):
        if item["slot"] == "weapon":
            variants.append(dict(Name=i, Kind="武器", Gear={"weapon": i}))
    if len({v["Name"] for v in variants}) != len(variants):
        raise ValueError("Duplicate variant")
    for v in variants:
        gear = v.get("Gear", {}).values()
        v["Missing"] = sorted(set(gear) - available.keys())
        v["Level"] = max((items[i]["level_req"] for i in gear), default=1)
    stages = []
    for s in lab["Stages"]:
        combat = world["combat"][s["Map"]]
        spawned = {v["monster"] for v in combat["spawns"]}
        if (s["Map"] not in cfg["Maps"] or len(s["Pack"]) != 3
                or not set(s["Pack"] + [s["Boss"]]) <= spawned or not combat["monsters"][s["Boss"]].get("boss")):
            raise ValueError(s)
        tier = max(d["tier"] for d in items.values() if d["slot"] == "weapon" and d["level_req"] <= s["Level"])
        stages.append(dict(s, Variants=[v for v in variants if v["Level"] <= s["Level"]
                           and (v["Kind"] != "武器" or items[v["Name"]]["tier"] == tier)]))
    return stages


def target(lab, item):
    return (lab["TierBudget"][item["tier"] - 1] * lab["SlotWeight"][item["slot"]]
            * lab["RarityWeight"][item["rarity"]])


def checkpoint_data(world, cfg, samples):
    return dict(content=world["content_version"], players=cfg, samples=[
        {k: row.get(k, []) for k in ("Profile", "Seed", "Checkpoints")} for row in samples])


def simulate(world, cfg, lab, stages, saved, go="go", parallel=6):
    if saved["content"] != world["content_version"] or saved["players"] != cfg:
        raise ValueError("World or virtual-player configuration changed. Regenerate checkpoints.")
    samples = saved["samples"]
    expected = {(p["Name"], cfg["Seed"] + i * 100003) for p in cfg["Profiles"] for i in range(cfg["Runs"])}
    if len(samples) != len(expected) or {(s["Profile"], s["Seed"]) for s in samples} != expected:
        raise ValueError("Unexpected profile or seed")
    for s in samples:
        checkpoints = s["Checkpoints"]
        if [c["Threshold"] for c in checkpoints] != cfg["Checkpoints"][:len(checkpoints)]:
            raise ValueError("Invalid checkpoint order")
    data = dict(Players=cfg, Samples=samples, Stages=stages, Prices=lab["Prices"],
                Rolls=lab["Rolls"], Seconds=lab["Seconds"])
    return players.server_test(world, data, go, parallel, "TestBuildLab", "BUILD_WORLD")


def compare(pairs):
    wins = [(a, b) for a, b in pairs if a["End"] == b["End"] == "clear"]
    def delta(key):
        return mean(b[key] - a[key] for a, b in pairs)

    changes = [int(b["End"] == "clear") - int(a["End"] == "clear") for a, b in pairs]
    costs = delta("Budget")
    dps = delta("DPS")
    return dict(name=pairs[0][1]["Name"], n=len(pairs), both=len(wins),
                wins=sum(b["End"] == "clear" for a, b in pairs),
                deaths=sum(b["End"] == "death" for a, b in pairs),
                rescued=changes.count(1), lost=changes.count(-1), winDelta=100*mean(changes),
                ttk=mean(a["Seconds"] - b["Seconds"] for a, b in wins) if wins else None,
                seconds=median([b["Seconds"] for a, b in pairs if b["End"] == "clear"])
                if any(b["End"] == "clear" for a, b in pairs) else None,
                healing=delta("Healed"), incoming=delta("Incoming"), hp=delta("HP"), ehp=delta("EHP"), dps=dps, budget=costs,
                dps10=10*dps/costs if costs > 1e-6 and "Applied" in pairs[0][1] else None,
                applied={k: mean(b["Applied"][k] for a, b in pairs) for k in pairs[0][1].get("Applied", {})})


def summarize(rows):
    groups = defaultdict(list)
    for row in rows:
        for profile in ("all", row["Profile"]):
            groups[row["Stage"], row["Encounter"], profile].append(row)
    result = []
    for (stage, encounter, profile), group in groups.items():
        variants = defaultdict(list)
        for row in group:
            base = row["Results"][0]
            for v in row["Results"]:
                variants[v["Name"]].append((base, v))
        levels = [r["Level"] for r in group]
        result.append(dict(stage=stage, encounter=encounter, profile=profile, levels=[min(levels), max(levels)],
                           rows=[compare(pairs) for pairs in variants.values()]))
    return result


def catalog(world, cfg, lab, costs):
    items = world["growth"][cfg["Home"]]["items"]
    available = sources(world, cfg["Home"])
    rows = []
    for key, values in costs.items():
        item = items[key]
        q = quantiles(values, n=10, method="inclusive")
        base = sum(lab["Prices"][k] * item.get(k + "_bonus", 0) for k in ("attack", "defense", "max_hp"))
        rows.append(dict(id=key, tier=item["tier"], slot=item["slot"], rarity=item["rarity"],
                         base=base, p10=q[0], p50=q[4], p90=q[8], target=target(lab, item),
                         locations=sorted(available.get(key, [])), available=key in available, effect=item.get("unique_effect", {}).get("display_name"),
                         set=item.get("set_id")))
    return sorted(rows, key=lambda r: (r["tier"], r["slot"], r["id"]))


def write_report(out, world, cfg, lab, stages, raw):
    labels = dict(players.NAMES)
    for folder in ("monsters", "maps", "items"):
        labels.update({k: d["display_name"] for k, d in run.records(folder).items()})
    labels.update({d["key"]: d["label"] for d in run.read(run.CONTENT / "character/core.json")["stats"]})
    g = world["growth"][cfg["Home"]]
    labels.update({i: v["display_name"] for i, v in g["items"].items()})
    for name, gear in lab["Builds"].items():
        sets = {g["items"][item].get("set_id") for item in gear.values()}
        if len(sets) == 1 and None not in sets:
            labels[name] = f'{name}（{g["sets"][sets.pop()]["display_name"]}）'
    raw["pairs"] = raw["pairs"] or []
    report = dict(content=world["content_version"], labels=labels, players=cfg, lab=lab, stages=stages,
                  summary=summarize(raw["pairs"]), catalog=catalog(world, cfg, lab, raw["costs"]),
                  fights=sum(len(r["Results"]) for r in raw["pairs"]))
    encoded = json.dumps(report, ensure_ascii=False, allow_nan=False)
    (out / "report.json").write_text(encoded, encoding="utf-8")
    (out / "raw.json").write_bytes(run.compiler.json_bytes(raw))
    html = (HERE / "builds.html").read_text(encoding="utf-8")
    (out / "index.html").write_text(html.replace("__REPORT__", encoded.replace("<", r"\u003c")), encoding="utf-8")
    print(report["fights"], "场对战", len(report["catalog"]), "件装备", out / "index.html")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--players", type=Path, default=HERE / "players.json")
    parser.add_argument("--config", type=Path, default=HERE / "embermoon.json")
    parser.add_argument("--lab", type=Path, default=HERE / "builds.json")
    parser.add_argument("--out", type=Path, default=run.ROOT / "build/balance/builds")
    parser.add_argument("--go", default="go")
    parser.add_argument("--parallel", type=int, default=6)
    parser.add_argument("--runs", type=int)
    parser.add_argument("--replay", type=Path)
    args = parser.parse_args()
    cfg, scenario, lab = map(run.read, (args.players, args.config, args.lab))
    world, maps = run.compile_input(scenario, world=True)
    cfg.update(Maps=maps + [cfg["Home"]], Seed=scenario["seed"])
    if args.runs is not None:
        cfg["Runs"] = args.runs
    stages = prepare(world, cfg, lab)
    args.out.mkdir(parents=True, exist_ok=True)
    if args.replay:
        saved = run.read(args.replay)
    else:
        saved = checkpoint_data(world, cfg, players.execute(world, cfg, args.go, args.parallel))
        (args.out / "checkpoints.json").write_bytes(run.compiler.json_bytes(saved))
    raw = simulate(world, cfg, lab, stages, saved, args.go, args.parallel)
    write_report(args.out, world, cfg, lab, stages, raw)


if __name__ == "__main__":
    main()
