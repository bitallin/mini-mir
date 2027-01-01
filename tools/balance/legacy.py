"""Late-game item families, targeted hunting and salvage-backed acquisition."""
import argparse
import math
from html import escape
from pathlib import Path
from statistics import median

import builds
import economy
import players
import reforge
import run

HERE = players.HERE


def expand(world, spec):
    items, families, drops, plans = {}, {}, {}, []
    routes = spec["Routes"]
    if [s["Level"] for s in routes] != sorted({s["Level"] for s in routes}):
        raise ValueError("Routes must be ordered")
    if (not routes or routes[0]["Level"] != 18 or not spec["Families"]
            or len({f["id"] for f in spec["Families"]}) != len(spec["Families"])
            or len({f["monster"] for f in spec["Families"]}) != len(spec["Families"])
            or [p["level"] for p in spec["Pieces"]] != list(range(18, 27))
            or len({p["slot"] for p in spec["Pieces"]}) != 9):
        raise ValueError("Invalid family or level schedule")
    if (set(spec["Exchange"]) != {"WaitMinutes", "Gold", "Moon"}
            or any(type(n) is not int or n <= 0 for n in [*spec["Exchange"].values(),
                   spec["ExtraMinutes"], spec["DropWeight"], spec["BossWeight"]])):
        raise ValueError("Expected positive recipe costs, durations and weights")

    goals = spec["Goals"]
    if (set(goals) != {"MinGainsPerHour", "MaxGapP90Minutes", "MinEightPercent", "MinNaturalShare"}
            or any(type(v) not in (int, float) or not math.isfinite(v) or v <= 0 for v in goals.values())
            or max(goals["MinEightPercent"], goals["MinNaturalShare"]) > 100):
        raise ValueError("Invalid growth goals")
    if (len({f["name"] for f in spec["Families"]}) != len(spec["Families"])
            or any([b["pieces"] for b in f["bonuses"]] != [2, 4, 8] for f in spec["Families"])):
        raise ValueError("Expected distinct family names and 2/4/8 milestones")
    source = run.records("items")
    affixes = run.records("affixes")

    def create(key, label, template, level, tier, rarity, base, pool):
        item = "item."+key
        if item in source or item in items:
            raise ValueError(item)
        old = source["item."+template]
        items[item] = dict(schema_version=1, id=item, display_name=label, kind="equipment",
                           asset=old["asset"], slot=old["slot"], tier=tier, rarity=rarity, level_req=level,
                           attack_bonus=base[0], defense_bonus=base[1], max_hp_bonus=base[2], starter=False,
                           affix_pool=["affix."+a for a in pool])
        return item

    for f in spec["Families"]:
        family = "set."+f["id"]
        families[family] = dict(display_name=f["name"], bonuses=f["bonuses"])
        plan = dict(Set=family, Gear=[])
        for p in spec["Pieces"]:
            slot = p["slot"]
            category = source["item."+p["assetFrom"]]["slot"]
            a, d, h = p["base"]
            pool = [v for v in f["affixes"] if category in affixes["affix."+v]["slots"]][:4]
            for fallback in ("keen", "vital", "bulwark", "resolve"):
                if len(pool) < 3 and fallback not in pool and category in affixes["affix."+fallback]["slots"]:
                    pool.append(fallback)
            item = create(f["id"]+"_"+category, f["name"]+p["name"], p["assetFrom"], p["level"],
                          p["tier"], p["rarity"], [round(a*f["attack"]), d, round(h*f["health"])], pool)
            items[item]["set_id"] = family
            plan["Gear"].append(dict(Slot=slot, Item=item))
            route = [r for r in routes if r["Level"] <= p["level"]][-1]
            drops.setdefault(route["Map"], {}).setdefault(f["monster"], {})[item] = spec["DropWeight"]
        plans.append(plan)
    for key, mid, item in spec["RetireDrops"]:
        drops[key][mid][item] = 0
    for key, mid, suffix, label, template, level, tier, base, pool in spec["BossRelics"]:
        item = create("relic_"+suffix, label, template, level, tier, "epic", base, pool)
        g = world["growth"][key]
        if not world["combat"][key]["monsters"][mid].get("boss"):
            raise ValueError("Expected boss "+mid)
        original = max(g["monsters"][mid]["drops"], key=lambda v: v["weight"])
        if mid in drops.setdefault(key, {}) or original["weight"] < spec["BossWeight"]:
            raise ValueError(mid)
        drops[key][mid] = {original["item"]: original["weight"]-spec["BossWeight"], item: spec["BossWeight"]}
    return dict(items=items, sets=families, drops=drops, plans=plans)


def scenarios(spec, runs, trials):
    scenario, cfg, lab, opts, design = [run.read(HERE/(k+".json")) for k in
                                        ("embermoon", "players", "builds", "economy", "reforge")]
    world, maps = run.compile_input(scenario, world=True)
    cfg.update(Maps=maps+[cfg["Home"]], Seed=scenario["seed"], Runs=runs, RecycleDuplicates=True)
    opts.update(Trials=trials, ExtraMinutes=spec["ExtraMinutes"])
    expansion = expand(world, spec)
    yield "anchor", reforge.apply(world, scenario, design), scenario, cfg, lab, opts
    candidate = reforge.apply(world, scenario, design, expansion)
    lab = dict(lab, TierBudget=lab["TierBudget"]+spec["TierBudget"], Builds=lab["Builds"].copy())
    for plan in expansion["plans"]:
        name = expansion["sets"][plan["Set"]]["display_name"]
        lab["Builds"][name+" · 全套"] = {p["Slot"]: p["Item"] for p in plan["Gear"]}
    # The lab already exercises every highest-tier weapon. Probe the other
    # trophies separately even when a play style bypasses optional bosses.
    for item, d in expansion["items"].items():
        if not d.get("set_id") and d["slot"] != "weapon":
            slot = next(p["slot"] for p in spec["Pieces"] if p["slot"].removesuffix("_1") == d["slot"])
            lab["Builds"]["首领 · "+d["display_name"]] = {slot: item}
    for key in ("natural", "exchange"):
        rules = dict(Plans=expansion["plans"], Routes=spec["Routes"], **spec["Exchange"], Redeem=key == "exchange")
        yield key, candidate, scenario, dict(cfg, Legacy=rules), lab, opts


def observe(row, labels, dry):
    # A level-up and the previous kill can share a timestamp. Stage membership
    # is assigned by the event stream, not reconstructed from rounded time.
    stages = row["stages"]
    start = sum(s["seconds"] for k, s in stages.items() if int(k) < 18)
    cap = row["end"] - stages.get(26, stages.get("26", {})).get("seconds", 0)
    gains = [s for s in row["swaps"] if s["effective"] and s["stage"] == 18]
    by_level = {level: 0 for level in range(18, 27)}
    for swap in row["swaps"]:
        if swap["effective"] and swap["stage"] >= 18:
            by_level[swap["level"]] += 1
    times = [s["at"] for s in gains]
    costs = [d for d in row["drops"].values() if d.get("exchange")]
    family = labels.get(row["family"])
    goals = row["builds"]
    return dict(profile=row["profile"], seed=row["seed"], family=family, stop=row["stop"], byLevel=by_level,
                minutes=(cap-start)/60, gains=len(gains), capMinutes=(row["end"]-cap)/60,
                longest=economy.gaps(start, cap, times, dry)["longest"]/60 if cap > start else None,
                capGains=sum(s["effective"] and s["stage"] == 26 for s in row["swaps"]),
                exchanges=len(costs), paidGains=sum(s["effective"] and s["exchange"] for s in row["swaps"]),
                gold=sum(d["gold"] for d in costs), moon=sum(d["moon"] for d in costs),
                milestones={k: goals[family+" · "+k].get("worn") for k in ("2 件", "4 件", "8 件", "全套")}
                if family else {}, retained=bool(family and goals[family+" · 全套"]["retained"]))


def aggregate(rows):
    done = [r for r in rows if r["stop"] == "complete"]
    minutes = sum(r["minutes"] for r in done)
    gains = sum(r["gains"] for r in done)
    return dict(n=len(rows), complete=len(done), gains=gains, rate=60*gains/minutes if minutes else None,
                longest=economy.band(r["longest"] for r in done), capZero=sum(not r["capGains"] for r in done),
                cap=sum(r["capGains"] for r in done), zero=sum(not r["gains"] for r in done),
                exchanges=sum(r["exchanges"] for r in done), paidGains=sum(r["paidGains"] for r in done),
                goals={k: economy.band(r["milestones"].get(k) for r in done)
                       for k in ("2 件", "4 件", "8 件", "全套")}, retained=sum(r["retained"] for r in done))


def compare(arms):
    def index(key):
        rows = arms[key]["rows"]
        result = {(r["profile"], r["seed"]): r for r in rows}
        if len(result) != len(rows):
            raise ValueError("Duplicate player")
        return result

    anchor, natural, exchange = map(index, ("anchor", "natural", "exchange"))
    if not anchor.keys() == natural.keys() == exchange.keys():
        raise ValueError("Unpaired campaigns")
    pairs = []
    for key, b in natural.items():
        a, c = anchor[key], exchange[key]
        if b["family"] != c["family"]:
            raise ValueError("Unpaired build")
        if any(r["stop"] != "complete" for r in (a, b, c)):
            continue
        pairs.append(dict(profile=b["profile"], seed=b["seed"], family=b["family"],
                          gainDelta=c["gains"]-a["gains"], gapDelta=c["longest"]-a["longest"],
                          recipeDelta=c["gains"]-b["gains"], recipeGap=c["longest"]-b["longest"],
                          rescued=c["retained"] and not b["retained"]))
    return pairs


def assess(arms, spec, pairs):
    a = arms["exchange"]
    s = a["summary"]
    n = s["n"]
    goals = spec["Goals"]
    checks = list(a["checks"])

    def add(name, value, low=None, high=None):
        status = "不足" if len(pairs) != n or value is None else (
            "通过" if (low is None or value >= low) and (high is None or value <= high) else "未达标")
        checks.append(dict(name=name, value=value, low=low, high=high, status=status))

    add("18–25 级每小时有效换装", s["rate"], goals["MinGainsPerHour"])
    add("18–25 级最长空窗 P90（分钟）", s["longest"]["p90"], high=goals["MaxGapP90Minutes"])
    add("目标八件穿齐率（%）", 100*s["goals"]["8 件"]["n"]/n, goals["MinEightPercent"])
    total = s["gains"]+s["cap"]
    add("18 级起有效提升来自自然掉落（%）",
        100*(total-s["paidGains"])/total if total else None, goals["MinNaturalShare"])
    add("兑换相对纯掉落的空窗变化中位数（分钟）",
        median(p["recipeGap"] for p in pairs) if pairs else None, high=0)
    uncovered = [d for d in a["supply"] if d["boss"] and not d["kills"]]
    add("旅程未击杀的专属首领数", len(uncovered), high=0)
    return checks


def analyze(key, world, cfg, ledger, metrics, spec, trials, lab):
    labels = {"set."+f["id"]: f["name"] for f in spec["Families"]}
    rows = [observe(r, labels, ledger["options"]["DrySeconds"]) for r in ledger["rows"]]
    summary = aggregate(rows)
    supply, probes = [], []
    if key != "anchor":
        items = world["growth"][cfg["Home"]]["items"]
        names = ledger["labels"]
        kills = {(s["map"], s["monster"]): s["kills"] for s in ledger["summary"]["all"]["sources"]}
        for m, g in world["growth"].items():
            if m not in cfg["Maps"]:
                continue
            for mid, reward in g["monsters"].items():
                for d in reward["drops"]:
                    i = d["item"]
                    if items[i].get("set_id") not in labels and not i.startswith("item.relic_"):
                        continue
                    item = items[i]
                    stats = ledger["summary"]["all"]["items"].get(i, {})
                    supply.append(dict(id=i, item=names[i], kills=kills.get((m, mid), 0),
                                       boss=bool(world["combat"][m]["monsters"][mid].get("boss")),
                                       attempts90=run.attempts(d["weight"]/100, .9), tier=item["tier"], level=item["level_req"],
                                       rarity=item["rarity"], map=names[m], monster=names[mid], weight=d["weight"],
                                       drops=stats.get("drops", 0), effective=stats.get("effective", 0),
                                       pool=[g["affixes"][v]["display_name"] for v in item["affix_pool"]]))
        expected = {p["Item"] for plan in cfg["Legacy"]["Plans"] for p in plan["Gear"]}
        expected.update("item.relic_"+r[2] for r in spec["BossRelics"])
        if len(supply) != len(expected) or {d["id"] for d in supply} != expected:
            raise ValueError("Unexpected exclusive sources")
        wanted = {f["name"]+" · 全套" for f in spec["Families"]}
        wanted.update("首领 · "+r[3] if items["item.relic_"+r[2]]["slot"] != "weapon" else "item.relic_"+r[2]
                      for r in spec["BossRelics"])
        for stage in lab["summary"]:
            if stage["profile"] != "all" or stage["encounter"] != "boss":
                continue
            for r in stage["rows"]:
                if r["name"] in wanted:
                    probes.append(dict(stage=stage["stage"], name=names.get(r["name"], r["name"]),
                                       n=r["n"], winDelta=r["winDelta"], ttk=r["ttk"],
                                       hp=r["hp"], dps=r["dps"], both=r["both"]))
    return dict(content=ledger["content"], rows=rows, summary=summary, supply=supply, probes=probes,
                checks=reforge.evaluate(metrics, cfg, run.read(HERE/"gates.json"), trials))


def publish(out, data):
    reforge.save(out/"report.json", data)
    names = dict(anchor="第五阶段", natural="新装 · 纯掉落", exchange="新装 · 开放兑换")
    def fmt(v):
        if v is None:
            return "—"
        return f"{v:.2f}" if isinstance(v, float) else escape(str(v))

    def table(headers, rows):
        return '<div><table><thead><tr>'+''.join(f'<th>{h}</th>' for h in headers.split())+(
            '</tr></thead><tbody>'+''.join('<tr>'+''.join(f'<td>{fmt(x)}</td>' for x in row)+'</tr>'
                                          for row in rows)+'</tbody></table></div>')

    arms, checks, pairs = data["arms"], data["checks"], data["pairs"]
    html = (HERE/"legacy.html").read_text(encoding="utf-8")
    recipe = data["spec"]["Exchange"]
    html = html.replace("__RECIPE__", f'达到穿戴等级后持续缺件 {recipe["WaitMinutes"]} 分钟，'
                        f'消耗 {recipe["Gold"]} 金币和 {recipe["Moon"]} 月华补一件，首领专属除外。')
    body = []
    for key, arm in arms.items():
        s = arm["summary"]
        body.append([names[key], f'{s["complete"]}/{s["n"]}', s["gains"], s["rate"], s["zero"],
                     s["longest"]["p50"], s["longest"]["p90"], s["cap"], s["capZero"],
                     s["exchanges"], s["paidGains"], s["retained"] if key != "anchor" else None])
    result = table("组别 完成 有效提升 每小时 零提升人数 空窗P50 空窗P90 满级提升 满级零提升人数 兑换 兑换有效 保留全套人数", body)
    result += '<p>'+''.join(f'<a href="{k}/index.html">{v}经济</a> <a href="{k}/lab/index.html">构筑实验</a>　'
                             for k, v in names.items())+'</p>'
    result += '<h2>逐级提升覆盖</h2><p>每格显示获得有效换装的角色数和完成者总数。等级停留时间不同，具体频率见经济报告。</p>'
    coverage = []
    for key, arm in arms.items():
        done = [r for r in arm["rows"] if r["stop"] == "complete"]
        coverage.append([names[key], *(f'{sum(r["byLevel"][lv] > 0 for r in done)} / {len(done)}'
                                       for lv in range(18, 27))])
    result += table("组别 18级 19级 20级 21级 22级 23级 24级 25级 26级", coverage)
    result += '<h2>同策略、同种子的变化</h2><p>正数代表次数增加或空窗延长。只比较三组均完成的角色。</p>'
    result += table("策略 种子 目标 相对第五阶段提升次数 空窗变化 兑换额外提升次数 兑换空窗变化 兑换补齐全套",
                    [[players.NAMES[p["profile"]], p["seed"], p["family"], p["gainDelta"], p["gapDelta"],
                      p["recipeDelta"], p["recipeGap"], "是" if p["rescued"] else "—"] for p in pairs])
    result += '<h2>按目标流派拆分</h2>'
    families = []
    for k in ("natural", "exchange"):
        for f in data["spec"]["Families"]:
            group = aggregate([r for r in arms[k]["rows"] if r["family"] == f["name"]])
            t = group["goals"]["8 件"]["p50"]
            families.append([names[k], f["name"], group["complete"], group["rate"], group["longest"]["p90"],
                             group["goals"]["8 件"]["n"], t/3600 if t is not None else None, group["retained"]])
    result += table("组别 流派 完成 每小时提升 空窗P90 八件人数 八件中位小时 保留九件人数", families)
    result += '<h2>构筑进度与兑换支出</h2><p>首次穿齐按开局后小时计，未穿齐留空。套装部位优先穿戴，战斗收益另行判定。</p>'
    result += table("组别 策略 种子 流派 两件 四件 八件 九件 金币 月华",
                    [[names[k], players.NAMES[r["profile"]], r["seed"], r["family"],
                      *(v/3600 if v is not None else None for v in r["milestones"].values()), r["gold"], r["moon"]]
                     for k in ("natural", "exchange") for r in arms[k]["rows"]])
    result += '<h2>开放兑换组 · 平衡验收</h2>'
    result += table("指标 实测 下限 上限 判定", [[c["name"], c["value"], c["low"], c["high"], c["status"]] for c in checks])
    result += '<h2>开放兑换组 · 首领战试穿</h2><p>隔离快照中与原装配对。节省秒数仅统计双方均胜，正数代表更快。试穿不计入实际获取。</p>'
    result += table("等级 试穿 配对数 胜率变化百分点 双胜数 节省秒数 余血变化 DPS变化",
                    [[r["stage"], r["name"], r["n"], r["winDelta"], r["both"], r["ttk"], r["hp"], r["dps"]]
                     for r in arms["exchange"]["probes"]])
    result += '<h2>开放兑换组 · 专属来源</h2><p>有效件数仅计自然掉落且经实战验证的独立实例。理论 P90 为独立、有归属权的常规击杀次数。击杀为零代表路线未覆盖。</p>'
    result += table("等级 阶级 品质 装备 地图 怪物 权重% 理论P90 击杀 掉落 有效 词缀池",
                    [[d["level"], d["tier"], {"rare":"稀有","epic":"史诗"}[d["rarity"]], d["item"], d["map"],
                      d["monster"], d["weight"], d["attempts90"], d["kills"], d["drops"], d["effective"], " · ".join(d["pool"])]
                     for d in sorted(arms["exchange"]["supply"], key=lambda d: d["level"])])
    status = f'{sum(c["status"] == "通过" for c in checks)} / {len(checks)} 项通过'
    (out/"index.html").write_text(html.replace("__STATUS__", status).replace("__RESULT__", result)
                                  .replace("__MIN__", str(data["spec"]["ExtraMinutes"])), encoding="utf-8")
    print(status, out/"index.html")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--design", type=Path, default=HERE/"legacy.json")
    parser.add_argument("--out", type=Path, default=run.ROOT/"build/balance/legacy")
    parser.add_argument("--go", default="go")
    parser.add_argument("--parallel", type=int, default=9)
    parser.add_argument("--runs", type=int, default=3)
    parser.add_argument("--trials", type=int, default=1)
    parser.add_argument("--strict", action="store_true")
    parser.add_argument("--replay", action="store_true")
    args = parser.parse_args()
    if args.parallel < 1:
        parser.error("Invalid parallelism")
    spec = run.read(args.design)
    arms = {}
    for key, world, scenario, cfg, lab, options in scenarios(spec, args.runs, args.trials):
        ledger, metrics = reforge.simulate(args.out/key, world, scenario, cfg, lab, options, args)
        arms[key] = analyze(key, world, cfg, ledger, metrics, spec, args.trials, run.read(args.out/key/"lab/report.json"))
    pairs = compare(arms)
    checks = assess(arms, spec, pairs)
    publish(args.out, dict(spec=spec, arms=arms, pairs=pairs, checks=checks))
    if args.strict and any(c["status"] != "通过" for c in checks):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
