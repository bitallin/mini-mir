"""Offline candidate compilation, paired campaigns and release gates."""
import argparse
from collections import Counter
import copy
import hashlib
import json
from pathlib import Path
from statistics import median
import tempfile

import builds
import economy
import players
import run

HERE = players.HERE


def adjust(g, combat, items, design, touched):
    g["player"]["xp_to_next"] = design["xp_to_next"]
    enhancement = design["enhance"]
    g["enhance"]["cap_by_tier"][:5] = enhancement["cap_by_tier"]
    g["enhance"]["percent_per_level"] = enhancement["percent_per_level"]
    for cost, gold in zip(g["enhance"]["costs"], enhancement["early_gold"]):
        cost["gold"] = gold
    for mid, reward in g["monsters"].items():
        if combat["monsters"][mid].get("boss"):
            continue
        touched.add(mid)
        tier = max((items[d["item"]]["tier"] for d in reward["drops"]
                    if items[d["item"]].get("slot") == "weapon"), default=1)
        for drop in reward["drops"]:
            slot = items[drop["item"]].get("slot")
            if slot:
                scale = design["weapon_percent" if slot == "weapon" else "gear_percent"][tier-1]
                drop["weight"] = max(1, round(drop["weight"]*scale/100))
        if mid in design["drop_weights"]:
            changes = {i: v for i, v in design["drop_weights"][mid].items()
                       if v or any(d["item"] == i for d in reward["drops"])}
            run.update_weights(dict(g, items=items), {mid: changes})


def apply(world, cfg, design, expansion=None):
    if design.keys() != {"xp_to_next", "item_stats", "enhance", "drop_weights", "weapon_percent", "gear_percent"}:
        raise ValueError("Unexpected design keys")
    run.validate(dict(cfg, item_stats=design["item_stats"], drop_weights={"candidate": design["drop_weights"]}))
    for key in ("weapon_percent", "gear_percent"):
        if len(design[key]) != 5 or any(type(v) is not int or not 0 < v <= 100 for v in design[key]):
            raise ValueError(key)
    enh = design["enhance"]
    if (enh.keys() != {"cap_by_tier", "percent_per_level", "early_gold"}
            or len(enh["cap_by_tier"]) != 5 or len(enh["early_gold"]) != 3):
        raise ValueError("Invalid enhancement schedule")
    curve = design["xp_to_next"]
    if any(a >= b for a, b in zip(curve, curve[1:])):
        raise ValueError("Expected increasing level costs")
    if len(curve) != world["growth"][cfg["route"][0][0]]["player"]["max_level"]-1:
        raise ValueError("XP curve does not match campaign level cap")
    items = run.records("items")
    for i, changes in design["item_stats"].items():
        if not items[i].get("slot"):
            raise ValueError(i)
        items[i].update(changes)
    profiles = run.records("growth")
    if expansion:
        items.update(expansion["items"])
    touched = set()
    # Recompile only the target continent. The live item catalog is shared by
    # continents, so never write a candidate back to content/items.
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        for folder in ("growth", "items"):
            (root/folder).mkdir()
        for i, item in items.items():
            (root/"items"/(i.removeprefix("item.")+".json")).write_bytes(run.compiler.json_bytes(item))
        for i, g in profiles.items():
            key = g["map"]
            if (world["atlas"]["maps"][key]["continent"] == cfg["continent"]
                    and g["player"]["max_level"] == len(design["xp_to_next"])+1):
                adjust(g, world["combat"][key], items, design, touched)
                if expansion:
                    g["sets"].update(expansion["sets"])
                    for mid, changes in expansion["drops"].get(key, {}).items():
                        run.update_weights(dict(g, items=items), {mid: changes})
                (root/"growth"/(i.removeprefix("growth.")+".json")).write_bytes(run.compiler.json_bytes(g))
        if design["drop_weights"].keys() - touched:
            raise ValueError("Unknown or protected boss drop table")
        _, changed = run.compiler.load_growth_content(
            run.SCHEMA, root/"items", root/"growth", None, None, run.records("maps"),
            world["combat"], run.records("monsters"), run.CONTENT/"affixes", check_assets=False)
    result = dict(world, growth={**world["growth"], **changed})
    result.pop("content_version")
    result["content_version"] = hashlib.sha256(run.compiler.json_bytes(result)).hexdigest()
    return result


def save(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, allow_nan=False), encoding="utf-8")


def fast(world, scenario, runs, go):
    # Same compiled world as the campaign. The benchmark ignores quest XP,
    # searching, skill rotations and gear enhancement, so it never gates timing.
    atlas = run.read(run.CONTENT/"atlas/atlas.json")["maps"]
    stages = []
    for key, target in scenario["route"]:
        combat = world["combat"][key]
        stages.append(dict(Map=key, Target=target, Level=atlas[key]["recommended_level"][0],
                           Player=combat["player"], Growth=world["growth"][key], Monsters=combat["monsters"]))
    data = dict(Character=world["character"], Stages=stages, Runs=runs, Seed=scenario["seed"],
                Gap=scenario["seconds_between_kills"], Transfer=scenario["seconds_per_transfer"])
    result = run.simulate(run.compiler.json_bytes(data), go)
    return run.summarize(scenario, data, run.records("maps"), result)


def simulate(out, world, scenario, cfg, lab, options, args, baseline=None):
    out.mkdir(parents=True, exist_ok=True)
    economy.prepare(world, cfg, lab, options)
    stages = builds.prepare(world, cfg, lab)
    cache = out/"campaign.json"
    signature = dict(content=world["content_version"], players=cfg, engine=engine_version())
    if args.replay:
        saved = run.read(cache)
        if any(saved.get(k) != v for k, v in signature.items()):
            raise ValueError(f"Stale campaign {cache}")
        samples = saved["samples"]
    else:
        samples = players.execute(world, cfg, args.go, args.parallel)
        save(cache, dict(signature, samples=samples))
    summary = players.summarize(samples)
    save(out/"players.json", summary)
    tables = fast(world, scenario, cfg["Runs"], args.go)
    save(out/"benchmark.json", tables)
    ledger = economy.report(world, cfg, lab, options, samples)
    if baseline:
        ledger["experiment"] = True
        ledger["paired"] = economy.paired(baseline, ledger)
    economy.write(out, ledger)
    raw = builds.simulate(world, cfg, lab, stages, builds.checkpoint_data(world, cfg, samples),
                          args.go, args.parallel)
    (out/"lab").mkdir(exist_ok=True)
    builds.write_report(out/"lab", world, cfg, lab, stages, raw)
    details = run.read(out/"lab/report.json")
    result = metrics(world, cfg, samples, tables, summary, ledger, details)
    save(out/"metrics.json", result)
    return ledger, result


def engine_version():
    digest = hashlib.sha256()
    for path in sorted((run.ROOT/"apps/server").glob("*.go")):
        if path.name == "endgame_test.go":  # Only consumes completed campaigns.
            continue
        digest.update(path.name.encode())
        digest.update(path.read_bytes())
    return digest.hexdigest()


def metrics(world, cfg, samples, tables, summary, ledger, lab):
    home = world["growth"][cfg["Home"]]
    rows = ledger["summary"]["all"]
    max_level = home["player"]["max_level"]
    last = next((s for s in rows["stages"] if s["level"] == max_level), None)
    auto = summary["profiles"]["auto"]
    catalog = [i for i in lab["catalog"] if i["available"] and i["base"] > 0]
    sets = {i["id"] for i in lab["catalog"] if i["set"]}
    bench = next(r[3] for r in tables["journey"] if r[0] == max_level and r[1] == "沿途换装")
    stage = next((s for s in lab["summary"] if s["stage"] == max_level and s["profile"] == "all"
                  and s["encounter"] == "boss"), None)
    base = stage["rows"][0] if stage else None
    occupancy = []
    for sample in samples:
        checkpoints = sample.get("Checkpoints", [])
        occupancy.append(max((len(cp["State"]["bag"])/cp["State"]["bag_capacity"]
                              for cp in checkpoints), default=0))
    first = []
    for s in samples:
        event = next((e for e in s["Economy"]["Events"] or [] if e["Kind"] == "enhance"), None)
        if event:
            first.append(event["At"])
    core = rows["goals"][0]
    moon = next(x for x in rows["goals"] if x["name"] == home["sets"]["set.moonward"]["display_name"]+" · 4 件")
    return dict(content=world["content_version"], runs=cfg["Runs"], n=len(samples), complete=rows["completed"],
                stops=dict(Counter(s["Stop"] for s in samples)), benchmark=bench/60,
                level=auto["LevelSeconds"]["median"]/3600 if auto["LevelSeconds"]["n"] else None,
                core=core["worn"]["p50"]/3600 if core["worn"]["n"] else None,
                ratio=summary["paired"]["LevelSeconds"]["median"], pairs=summary["paired"]["LevelSeconds"]["n"],
                firstEnhance=economy.band(first), saturated=sum(v >= 1 for v in occupancy), full=sum(r["Denied"].get("bag_full", 0) for r in samples),
                budgetError=median(abs(i["p50"]/i["target"]-1)*100 for i in catalog),
                missing=sorted(i["id"] for i in lab["catalog"] if i["id"] in sets and not i["available"]),
                capBossWin=100*base["wins"]/base["n"] if base else None,
                moon=moon["worn"], capReached=last["reached"] if last else 0,
                noGain=100*last["noGain"]/last["reached"] if last else None,
                longest=rows["longest"]["p90"]/60, dry=rows["dryShare"],
                stages=rows["stages"], profiles=summary["profiles"], goals=rows["goals"],
                fights=lab["fights"]+ledger["fights"])


def evaluate(m, cfg, rules, trials):
    targets = cfg["Targets"]
    checks = []

    def check(name, value, low, high, unit="", enough=True):
        status = "不足" if value is None or not enough else (
            "通过" if (low is None or low <= value) and (high is None or value <= high) else "未达标")
        checks.append(dict(name=name, value=value, low=low, high=high, unit=unit, status=status))

    done = m["complete"] == m["n"]
    tolerance = rules["levelTolerancePercent"]/100
    check("每种策略的种子数", m["runs"], rules["minSeeds"], None)
    check("每种遭遇配对数", trials, rules["minTrials"], None)
    check("完成观察", 100*m["complete"]/m["n"], 100, 100, "%")
    check("自动满级中位数", m["level"], targets["LevelHours"]*(1-tolerance),
          targets["LevelHours"]*(1+tolerance), "小时", m["profiles"]["auto"]["LevelSeconds"]["n"] == m["runs"])
    check("原核心装备首次穿齐中位数", m["core"], *targets["CoreHours"], "小时",
          m["goals"][0]["worn"]["n"] == m["n"])
    check("同种子自动与手动满级耗时比", m["ratio"], *targets["ManualRatio"], "倍", m["pairs"] == m["runs"])
    check("装备预算绝对偏差中位数", m["budgetError"], 0, rules["maxBudgetErrorPercent"], "%")
    check("无来源套装部件", len(m["missing"]), 0, 0, "件")
    check("月卫四件实际穿齐率", 100*m["moon"]["n"]/m["n"], rules["minMoonFourPercent"], 100, "%", done)
    check("首次强化 P90", (m["firstEnhance"]["p90"] or 0)/60, 0, rules["maxFirstEnhanceMinutes"], "分钟",
          m["firstEnhance"]["n"] == m["n"])
    check("满级阶段零有效换装占比", m["noGain"], 0, rules["maxCapNoGainPercent"], "%", done)
    check("全程超出空窗阈值的时间占比", m["dry"], 0, rules["maxDrySharePercent"], "%", done)
    check("成长快照中出现满包的角色", m["saturated"], 0, 0, "人", done)
    check("背包满拒绝", m["full"], 0, 0, "次")
    return checks


def calibrate(design, m, cfg, rules):
    """Propose one bounded XP correction. A proposal still needs a fresh campaign."""
    auto = m["profiles"]["auto"]["LevelSeconds"]
    if auto["n"] != m["runs"] or not auto["median"]:
        return None
    scale = cfg["Targets"]["LevelHours"]*3600/auto["median"]
    if abs(auto["median"]/(cfg["Targets"]["LevelHours"]*3600)-1) <= rules["levelTolerancePercent"]/100:
        return None
    step = rules["maxCalibrationStepPercent"]/100
    scale = min(1+step, max(1-step, scale))
    design = copy.deepcopy(design)
    curve = design["xp_to_next"]
    for i in range(2, len(curve)):
        ceiling = 1000000 - (len(curve)-1-i)
        curve[i] = min(ceiling, max(curve[i-1]+1, round(curve[i]*scale)))
    return design


def publish(root, cfg, opts, rules, live, rounds):
    for entry in rounds:
        entry["checks"] = evaluate(entry["metrics"], cfg, rules, opts["Trials"])
    report = dict(recycle=cfg.get("RecycleDuplicates", False), liveChecks=evaluate(live, cfg, rules, opts["Trials"]), targets=cfg["Targets"], rules=rules, options=opts, live=live, rounds=rounds)
    save(root/"report.json", report)
    html = (HERE/"reforge.html").read_text(encoding="utf-8")
    encoded = json.dumps(report, ensure_ascii=False, allow_nan=False).replace("<", r"\u003c")
    (root/"index.html").write_text(html.replace("__REPORT__", encoded), encoding="utf-8")
    failed = [c["name"] for c in rounds[-1]["checks"] if c["status"] != "通过"]
    print(root/"index.html", "未通过或样本不足", failed)
    return not failed


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--design", type=Path, default=HERE/"reforge.json")
    parser.add_argument("--gates", type=Path, default=HERE/"gates.json")
    parser.add_argument("--out", type=Path, default=run.ROOT/"build/balance/reforge")
    parser.add_argument("--runs", type=int, default=3)
    parser.add_argument("--trials", type=int, default=1)
    parser.add_argument("--iterations", type=int, default=1)
    parser.add_argument("--limit-minutes", type=int)
    parser.add_argument("--parallel", type=int, default=9)
    parser.add_argument("--go", default="go")
    parser.add_argument("--strict", action="store_true")
    parser.add_argument("--keep-perfect", action="store_true", help="Never recycle duplicate perfect drops")
    parser.add_argument("--replay", action="store_true")
    args = parser.parse_args()
    if not 1 <= args.iterations <= 10 or args.parallel < 1:
        parser.error("Invalid iterations or parallelism")
    design, rules = run.read(args.design), run.read(args.gates)
    if (rules.keys() != run.read(HERE/"gates.json").keys() or
            any(type(v) is not int or v <= 0 or (k.endswith("Percent") and v > 100) for k, v in rules.items())):
        parser.error("Invalid gate thresholds")
    scenario, cfg, lab, opts = [run.read(HERE/(k+".json")) for k in ("embermoon", "players", "builds", "economy")]
    opts["Trials"] = args.trials
    world, maps = run.compile_input(scenario, world=True)
    cfg.update(Maps=maps+[cfg["Home"]], Seed=scenario["seed"], Runs=args.runs)
    if not args.keep_perfect:
        cfg["RecycleDuplicates"] = True
    if args.limit_minutes is not None:
        cfg["LimitMinutes"] = args.limit_minutes
    candidate = apply(world, scenario, design)
    baseline, live = simulate(args.out/"live", world, scenario, cfg.copy(), lab, opts, args)
    rounds = []
    for i in range(args.iterations):
        folder = "candidate" if i == 0 else f"candidate-{i+1}"
        out = args.out/folder
        _, result = simulate(out, candidate, scenario, cfg.copy(), lab, opts, args, baseline)
        rounds.append(dict(folder=folder, metrics=result, design=design))
        save(out/"design.json", design)
        passed = publish(args.out, cfg, opts, rules, live, rounds)
        proposal = calibrate(design, result, cfg, rules)
        if not proposal or proposal == design:
            (out/"next.json").unlink(missing_ok=True)
            break
        candidate = apply(world, scenario, proposal)
        save(out/"next.json", proposal)
        design = proposal
    if args.strict and not passed:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
