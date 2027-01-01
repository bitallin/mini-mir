"""Follow individual drops through a campaign and score the actual swaps."""
import argparse
from collections import Counter, defaultdict
import json
import math
from pathlib import Path
from statistics import mean, median

import builds
import players
import run

HERE = players.HERE
# Seconds are float divisions, so an exact-threshold gain (23.00s -> 21.85s is
# precisely 5%) can evaluate a hair below the integer threshold.
EPSILON = 1e-9


def prepare(world, cfg, lab, options):
    builds.prepare(world, cfg, lab)
    cfg.pop("Checkpoints")
    for key, lo, hi in (("ExtraMinutes", 0, 1440), ("Trials", 1, 20), ("DrySeconds", 1, 86400),
                        ("MinTimeGainPercent", 1, 100), ("MinHealthGainPoints", 1, 100)):
        if type(options[key]) is not int or not lo <= options[key] <= hi:
            raise ValueError(key)
    cfg["Economy"] = {k: lab[k] for k in ("Prices", "Stages", "Seconds")}
    cfg["Economy"].update({k: options[k] for k in ("ExtraMinutes", "Trials")})


def judge(fights, options):
    # Changes in clear count outrank speed and remaining HP. A gain in one
    # encounter cannot compensate for lost clears in the other.
    gains, losses, details = [], [], {}
    for mode in ("pack", "boss"):
        pairs = [(f["Before"], f["After"]) for f in fights if f["Encounter"] == mode]
        if len(pairs) != options["Trials"]:
            raise ValueError("Incomplete paired trials")
        comparison = builds.compare(pairs)
        wins = [(a, b) for a, b in pairs if a["End"] == b["End"] == "clear"]
        speed = median([100*(1-b["Seconds"]/a["Seconds"]) for a, b in wins]) if wins else None
        hp = median([b["HP"]-a["HP"] for a, b in wins]) if wins else None
        net = comparison["rescued"] - comparison["lost"]
        details[mode] = dict(net=net, both=len(wins), speed=speed, hp=hp)
        if net > 0:
            gains.append(mode)
        elif net < 0:
            losses.append(mode)
        elif len(wins) > len(pairs)//2 and (speed >= options["MinTimeGainPercent"] - EPSILON
                                           or hp >= options["MinHealthGainPoints"] - EPSILON):
            gains.append(mode)
    return dict(effective=bool(gains and not losses), gains=gains, losses=losses, details=details,
                budget=comparison["budget"])


def gaps(start, end, times, dry):
    points = [start, *times, end]
    durations = [b-a for a, b in zip(points, points[1:])]
    longest = max(durations)
    index = durations.index(longest)
    return dict(longest=longest, start=points[index], finish=points[index+1], dry=sum(max(0, d-dry) for d in durations),
                tail=end-points[-2], first=times[0]-start if times else None)


def targets(lab, cfg, growth):
    goals = {"核心装备": dict(tier=cfg["Core"]["WeaponTier"], pieces=cfg["Core"]["SetPieces"])}
    for key, family in growth["sets"].items():
        for rule in family["bonuses"]:
            pieces = rule["pieces"]
            goals[f'{family["display_name"]} · {pieces} 件'] = dict(family=key, pieces=pieces)
    for name, gear in lab["Builds"].items():
        goals[name] = dict(gear=gear)
    return goals


def matches(goal, items, worn, defs):
    if "gear" in goal:
        if worn is not None:
            return all(worn.get(slot) == i for slot, i in goal["gear"].items())
        return not (Counter(goal["gear"].values()) - Counter(items))
    if goal.get("tier") and not any(defs[i]["slot"] == "weapon" and defs[i]["tier"] >= goal["tier"]
                                   for i in items):
        return False
    counts = Counter(defs[i]["set_id"] for i in set(items) if defs[i].get("set_id"))
    best = counts[goal["family"]] if "family" in goal else max(counts.values(), default=0)
    return best >= goal["pieces"]


def journey(sample, growth, goals, levels, options):
    defs = growth["items"]
    owned = {"starter": growth["player"]["starter_item"]}
    worn = {"weapon": "starter"}
    achieved = {name: {} for name in goals}
    stages, drops, swaps, kills = {}, {}, [], []
    start, current, last_kill = 0, 1, None
    stages[current] = Counter()
    for e in sample["Economy"]["Events"] or []:
        kind, at, level = e["Kind"], e["At"], e["Level"]
        if kind == "levelup":
            stage = max(v for v in levels if v <= level)
            if stage != current:
                stages[current]["seconds"] = at-start
                start, current = at, stage
                stages[current] = Counter()
        stat = stages[current]
        if kind == "kill":
            last_kill = dict(stage=current, map=e["Map"], monster=e["Monster"], at=at)
            kills.append(last_kill)
            stat["kills"] += 1
        elif kind == "loot":
            # XP may level the player between the kill and its loot event.
            if not last_kill or last_kill["at"] != at or last_kill["monster"] != e["Monster"]:
                raise ValueError("Unmatched loot")
            drops[e["Drop"]] = dict(last_kill, item=e["Item"])
            stages[last_kill["stage"]]["drops"] += 1
        elif kind == "pickup":
            owned[e["Instance"]] = e["Item"]
            drop = drops[e["Drop"]]
            drop.update(pickup=at, budget=e.get("Budget", 0))
            stat["picked"] += 1
            stat["budget"] += drop["budget"]
        elif kind == "exchange":
            owned[e["Instance"]] = e["Item"]
            drops[e["Drop"]] = dict(stage=current, map=e["Map"], monster="exchange", at=at,
                                     item=e["Item"], exchange=True, gold=e["Gold"], moon=e["Moon"])
            stat["exchanged"] += 1
            stat["exchangeGold"] += e["Gold"]
            stat["exchangeMoon"] += e["Moon"]
        elif kind == "kit":
            items = e["Items"]
            owned.update(zip(items[::2], items[1::2], strict=True))
            stat["kit"] += len(items)//2
        elif kind == "equip":
            if owned[e["Instance"]] != e["Item"]:
                raise ValueError("Unmatched equipment instance")
            worn[e["Slot"]] = e["Instance"]
            if e.get("Drop"):
                result = judge(e["Fights"], options)
                drop = drops[e["Drop"]]
                drop.setdefault("equipped", at)
                stat["swaps"] += 1
                swaps.append(dict(result, at=at, stage=current, item=e["Item"], slot=e["Slot"],
                                  origin=e["Drop"], level=level, exchange=drop.get("exchange", False)))
                if result["effective"]:
                    stat["effective"] += 1
                    drop.setdefault("effective", at)
            else:
                stat["kitSwaps"] += 1
        elif kind == "salvage":
            for key in e["Items"]:
                del owned[key]
            stat["salvaged"] += len(e["Items"])
            stat["goldIn"] += e.get("Gold", 0)
            stat["moonIn"] += e.get("Moon", 0)
        elif kind == "enhance":
            stat["enhanced"] += 1
            stat["goldOut"] += e.get("Gold", 0)
            stat["moonOut"] += e.get("Moon", 0)
        elif kind == "bag_full":
            stat["full"] += 1
        if kind in ("kit", "levelup", "pickup", "equip", "exchange"):
            available = [i for i in owned.values() if defs[i]["level_req"] <= level]
            equipped = {slot: owned[key] for slot, key in worn.items()}
            for name, goal in goals.items():
                state = achieved[name]
                if "ready" not in state and matches(goal, available, None, defs):
                    state["ready"] = at
                if kind == "equip" and "worn" not in state and matches(goal, equipped.values(), equipped, defs):
                    state.update(worn=at, kills=len(kills))
    end = sample["Seconds"]
    stages[current]["seconds"] = end-start
    start = 0
    for stage, stat in stages.items():
        times = [s["at"] for s in swaps if s["effective"] and s["stage"] == stage]
        finish = start+stat["seconds"]
        stat["longest"] = gaps(start, finish, times, options["DrySeconds"])["longest"]
        start = finish
    equipped = {slot: owned[key] for slot, key in worn.items()}
    for name, goal in goals.items():
        achieved[name]["retained"] = matches(goal, equipped.values(), equipped, defs)
    effective = [s["at"] for s in swaps if s["effective"]]
    if (len(kills) != sample["Kills"] or sum(s["salvaged"] for s in stages.values()) != sample["Salvaged"]
            or equipped != sample["Equipment"] or achieved["核心装备"].get("worn", 0) != sample["CoreSeconds"]):
        raise ValueError("Economy ledger disagrees with the server")
    window = gaps(0, end, effective, options["DrySeconds"])

    def inside(at):
        return window["start"] < at <= window["finish"]

    window["killsDuring"] = sum(inside(k["at"]) for k in kills)
    window["picksDuring"] = sum(inside(d["pickup"]) for d in drops.values() if "pickup" in d)
    window["missesDuring"] = sum(inside(s["at"]) and not s["effective"] for s in swaps)
    window["open"] = not effective or window["finish"] > effective[-1]
    return dict(profile=sample["Profile"], seed=sample["Seed"], family=sample.get("Family"), stop=sample["Stop"], end=end,
                stages=stages, builds=achieved, swaps=swaps, drops=drops, kills=kills,
                **window)


def band(values):
    values = sorted(x for x in values if x is not None)
    return dict(n=len(values), p50=median(values) if values else None,
                p90=values[math.ceil(.9*len(values))-1] if values else None)


def describe(rows, goals, levels, dry):
    stages = []
    for level in levels:
        reached = [r["stages"][level] for r in rows if level in r["stages"]]
        if not reached:
            continue
        total = sum(reached, Counter())
        total.pop("longest", None)
        hours = total["seconds"]/3600
        stages.append(dict(level=level, reached=len(reached), total=total,
                           noGain=sum(not s["effective"] for s in reached),
                           pickedHour=total["picked"]/hours if hours else None,
                           gainHour=total["effective"]/hours if hours else None,
                           per100=100*total["effective"]/total["kills"] if total["kills"] else None,
                           gap=band(s["longest"] for s in reached),
                           dryPlayers=sum(s["longest"] >= dry for s in reached)))
    milestones = []
    for name in goals:
        states = [r["builds"][name] for r in rows]
        milestones.append(dict(name=name, ready=band(s.get("ready") for s in states),
                               worn=band(s.get("worn") for s in states),
                               kills=band(s.get("kills") for s in states),
                               retained=sum(s["retained"] for s in states)))
    sources = defaultdict(Counter)
    items = defaultdict(Counter)
    for r in rows:
        for k in r["kills"]:
            sources[k["map"], k["monster"]]["kills"] += 1
        for d in r["drops"].values():
            if d.get("exchange"):
                continue
            for stats in (sources[d["map"], d["monster"]], items[d["item"]]):
                stats["drops"] += 1
                for action in ("pickup", "equipped", "effective"):
                    stats[action] += action in d
                stats["budget"] += d.get("budget", 0)
    return dict(n=len(rows), completed=sum(r["stop"] == "complete" for r in rows),
                first=band(r["first"] for r in rows), longest=band(r["longest"] for r in rows),
                tail=band(r["tail"] for r in rows), dryPlayers=sum(r["longest"] >= dry for r in rows),
                dryShare=100*sum(r["dry"] for r in rows)/sum(r["end"] for r in rows),
                stages=stages, goals=milestones, items=items,
                sources=[dict(map=m, monster=k, **stats) for (m, k), stats in sources.items()])


def report(world, cfg, lab, options, samples):
    expected = {(p["Name"], cfg["Seed"]+i*100003) for p in cfg["Profiles"] for i in range(cfg["Runs"])}
    if len(samples) != len(expected) or {(s["Profile"], s["Seed"]) for s in samples} != expected:
        raise ValueError("Unexpected player or seed")
    growth = world["growth"][cfg["Home"]]
    levels = sorted({1, *(s["Level"] for s in lab["Stages"])})
    goals = targets(lab, cfg, growth)
    rows = [journey(s, growth, goals, levels, options) for s in samples]
    names = dict(players.NAMES)
    for folder in ("maps", "monsters", "items"):
        names.update({k: d["display_name"] for k, d in run.records(folder).items()})
    names.update({i: v["display_name"] for i, v in growth["items"].items()})
    names["exchange"] = "回收兑换"
    profiles = ["all", *[p["Name"] for p in cfg["Profiles"]]]
    summary = {p: describe([r for r in rows if p == "all" or r["profile"] == p],
                           goals, levels, options["DrySeconds"]) for p in profiles}
    sources = builds.sources(world, cfg["Home"])
    missing = {k: sorted(set(v.values()) - sources.keys()) for k, v in lab["Builds"].items()}
    for name, goal in goals.items():
        if "family" in goal:
            family = {i for i, d in growth["items"].items() if d.get("set_id") == goal["family"]}
            if len(family & sources.keys()) < goal["pieces"]:
                missing[name] = sorted(family - sources.keys())
    return dict(content=world["content_version"], experiment=bool(cfg.get("Legacy")), players=cfg, options=options, goals=goals,
                summary=summary, labels=names, levels=levels, missing=missing, rows=rows,
                fights=sum(len(e.get("Fights", []))*2 for s in samples for e in s["Economy"]["Events"] or []))


def paired(base, data):
    if any(base[k] != data[k] for k in ("players", "options", "goals", "levels")):
        raise ValueError("Paired comparison requires identical policies, trials and scoring")
    old = {(r["profile"], r["seed"]): r for r in base["rows"]}
    if old.keys() != {(r["profile"], r["seed"]) for r in data["rows"]}:
        raise ValueError("Missing pairs")
    output = {}
    for name in data["summary"]:
        output[name] = []
        for level in data["levels"]:
            pairs = []
            for row in data["rows"]:
                if name not in ("all", row["profile"]):
                    continue
                before = old[row["profile"], row["seed"]]["stages"]
                a = before.get(str(level), before.get(level))
                b = row["stages"].get(level)
                if a and b:
                    pairs.append((a, b))
            if pairs:
                output[name].append(dict(level=level, n=len(pairs),
                    picked=mean(b.get("picked", 0)-a.get("picked", 0) for a, b in pairs),
                    effective=mean(b.get("effective", 0)-a.get("effective", 0) for a, b in pairs),
                    noGain=sum((not b.get("effective"))-(not a.get("effective")) for a, b in pairs),
                    gap=median(b["longest"]-a["longest"] for a, b in pairs)))
    return output


def write(out, data):
    encoded = json.dumps(data, ensure_ascii=False, allow_nan=False)
    (out/"report.json").write_text(encoded, encoding="utf-8")
    # The full kill ledger remains in report.json. The offline viewer only
    # needs origins for the gear the character actually wore.
    preview = []
    for row in data["rows"]:
        preview.append(dict(row, kills=[], drops={s["origin"]: row["drops"][s["origin"]] for s in row["swaps"]}))
    encoded = json.dumps(dict(data, rows=preview), ensure_ascii=False, allow_nan=False)
    template = (HERE/"economy.html").read_text(encoding="utf-8")
    (out/"index.html").write_text(template.replace("__REPORT__", encoded.replace("<", r"\u003c")), encoding="utf-8")
    for name, group in data["summary"].items():
        print(data["labels"].get(name, "全部"), "样本", group["n"], "最长空窗（秒）", group["longest"])
    print(data["fights"], "场换装对战", out/"index.html")


def main():
    parser = argparse.ArgumentParser()
    for key, name in (("players", "players"), ("config", "embermoon"), ("lab", "builds"), ("economy", "economy")):
        parser.add_argument("--"+key, type=Path, default=HERE/(name+".json"))
    parser.add_argument("--experiment", type=Path)
    parser.add_argument("--replay", type=Path)
    parser.add_argument("--baseline", type=Path)
    parser.add_argument("--out", type=Path, default=run.ROOT/"build/balance/economy")
    parser.add_argument("--go", default="go")
    parser.add_argument("--parallel", type=int, default=6)
    parser.add_argument("--runs", type=int)
    args = parser.parse_args()
    cfg, scenario, lab, options = map(run.read, (args.players, args.config, args.lab, args.economy))
    if args.experiment:
        patch = run.read(args.experiment)
        if patch.keys() - {"seed", "monster_hp_multiplier", "xp_multiplier", "drop_weights", "item_stats"}:
            parser.error("Unsupported economy experiment")
        scenario.update(patch)
    world, maps = run.compile_input(scenario, world=True)
    cfg.update(Maps=maps+[cfg["Home"]], Seed=scenario["seed"])
    if args.runs is not None:
        cfg["Runs"] = args.runs
    prepare(world, cfg, lab, options)
    args.out.mkdir(parents=True, exist_ok=True)
    if args.replay:
        saved = run.read(args.replay)
        if saved["content"] != world["content_version"] or saved["players"] != cfg:
            parser.error("World or simulation changed. Regenerate the campaign.")
        samples = saved["samples"]
    else:
        samples = players.execute(world, cfg, args.go, args.parallel)
        saved = dict(content=world["content_version"], players=cfg, samples=samples)
        (args.out/"raw.json").write_text(json.dumps(saved, ensure_ascii=False), encoding="utf-8")
    data = report(world, cfg, lab, options, samples)
    data["experiment"] = patch if args.experiment else None
    if args.baseline:
        baseline = run.read(args.baseline)
        data["paired"] = paired(baseline, data)
        data["baselineContent"] = baseline["content"]
    write(args.out, data)


if __name__ == "__main__":
    main()
