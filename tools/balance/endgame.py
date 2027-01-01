"""Resume level-cap snapshots for paired boss contracts and targeted upgrades."""
import argparse
import hashlib
from pathlib import Path

import builds
import economy
import legacy
import players
import reforge
import run

HERE = players.HERE


def validate(spec, base):
    def positive(v):
        return type(v) is int and v > 0

    contracts = spec["Contracts"]
    slots = [p["slot"] for p in base["Pieces"]]
    if (sorted(x for c in contracts for x in c["Slots"]) != sorted(slots)
            or sorted((c["Map"], c["Boss"]) for c in contracts) != sorted((r[0], r[1]) for r in base["BossRelics"])
            or any(not c["Slots"] or not positive(c[k]) for c in contracts for k in ("HP", "Damage"))):
        raise ValueError("Every slot needs one boss and every boss needs a contract")
    if (spec["Windows"] != [20, 30, 40, 50, 60] or spec["Hours"] != 60
            or any(not positive(spec[k]) for k in ("PreparationSeconds", "TransferSeconds", "RecoverySeconds",
                                                    "TrialSeconds", "Trials", "PackHP", "PackDamage")) or spec["Trials"] > 20):
        raise ValueError("Invalid observation window")
    if [r["Tier"] for r in spec["Ranks"]] != [9, 10]:
        raise ValueError("Expected two ranks")
    if (set(spec["Gates"]) != {"MaxGapHours", "MinT9By35", "MinT10By55", "MinPerfectBy60", "MaxDpsSpread"}
            or not all(positive(n) for n in spec["Gates"].values())):
        raise ValueError("Invalid gates")
    for r in [*spec["Ranks"], spec["Perfect"]]:
        if any(not positive(r[k]) for k in ("Gold", "Moon", "Chance", "Pity")) or r["Chance"] > 84:
            raise ValueError("Invalid contract or exchange")
    if set(spec["Paths"]) != {"set."+f["id"] for f in base["Families"]}:
        raise ValueError("Missing build")
    for p in spec["Paths"].values():
        if not p["Priority"] or not set(p["Priority"]) <= set(slots):
            raise ValueError("Unknown priority slot")


def extend(world, base, spec):
    validate(spec, base)
    expansion = legacy.expand(world, base)
    targets = {}
    for plan in expansion["plans"]:
        path = spec["Paths"][plan["Set"]]
        order = dict.fromkeys(path["Priority"]+[d["Slot"] for d in plan["Gear"]])
        parts = {d["Slot"]: d["Item"] for d in plan["Gear"]}
        targets[plan["Set"]] = []
        for slot in order:
            old = expansion["items"][parts[slot]]
            ids = []
            for rank in spec["Ranks"]:
                item = old["id"]+"_t"+str(rank["Tier"])
                attack = rank["Weapon"] if slot == "weapon" else old["attack_bonus"]+rank["Attack"]+path["Attack"]
                expansion["items"][item] = dict(old, id=item, display_name=rank["Name"]+old["display_name"],
                    level_req=26, tier=rank["Tier"], rarity="epic", attack_bonus=attack,
                    defense_bonus=old["defense_bonus"]+rank["Defense"],
                    max_hp_bonus=old["max_hp_bonus"]+rank["Health"]+path["Health"])
                ids.append(item)
            master = expansion["items"][ids[-1]]
            perfect = ids[-1]+"_perfect"
            expansion["items"][perfect] = dict(master, id=perfect, display_name="极境"+old["display_name"],
                attack_bonus=min(200, master["attack_bonus"]+spec["Perfect"]["Attack"]),
                max_hp_bonus=master["max_hp_bonus"]+spec["Perfect"]["Health"])
            ids.append(perfect)
            targets[plan["Set"]].append(dict(Slot=slot, Items=ids))
    return expansion, targets


def prepare(spec, cache, args):
    base = run.read(HERE/"legacy.json")
    _, start, scenario, cfg, lab, opts = list(legacy.scenarios(base, args.runs, args.source_trials))[-1]
    economy.prepare(start, cfg, lab, opts)
    builds.prepare(start, cfg, lab)
    signature = dict(engine=reforge.engine_version(), players=cfg, content=start["content_version"])
    if cache.exists():
        saved = run.read(cache)
        if any(saved.get(k) != v for k, v in signature.items()):
            raise ValueError(f"Stale campaign {cache}, regenerate with make balance-legacy or choose --campaign")
    else:
        saved = dict(signature, samples=players.execute(start, cfg, args.go, args.parallel))
        cache.parent.mkdir(parents=True, exist_ok=True)
        reforge.save(cache, saved)
    samples = []
    for s in saved["samples"]:
        cp = next((c for c in s["Checkpoints"] if c["Threshold"] == 26), None)
        if not cp or cp["Seconds"] != s["LevelSeconds"] or cp["State"]["level"] != 26:
            raise ValueError("Missing first cap checkpoint")
        samples.append(dict(Profile=s["Profile"], Seed=s["Seed"], Family=s["Family"], Checkpoints=[cp]))
    expected = {(p["Name"], cfg["Seed"]+i*100003) for p in cfg["Profiles"] for i in range(cfg["Runs"])}
    if len(samples) != len(expected) or {(s["Profile"], s["Seed"]) for s in samples} != expected:
        raise ValueError("Unpaired source campaign")
    world, _ = run.compile_input(scenario, world=True)
    expansion, targets = extend(world, base, spec)
    candidate = reforge.apply(world, scenario, run.read(HERE/"reforge.json"), expansion)
    return candidate, dict(Players=cfg, Samples=samples, Rules=spec, Targets=targets, Prices=lab["Prices"])


def cumulative(events, options):
    """Compare with the last significant loadout, on unchanged encounter seeds."""
    baseline, times = {}, []
    for event in events:
        if event["At"] <= 20*3600 or not event.get("Fights"):
            continue
        fights = event["Fights"]
        if not baseline:
            baseline = {(f["Encounter"], f["Seed"]): f["Before"] for f in fights}
        current = {(f["Encounter"], f["Seed"]): f["After"] for f in fights}
        if current.keys() != baseline.keys() or len(current) != len(fights):
            raise ValueError("Changed encounter seeds")
        pairs = [dict(f, Before=baseline[f["Encounter"], f["Seed"]]) for f in fights]
        if economy.judge(pairs, options)["effective"]:
            times.append(event["At"])
            baseline = current
    return times


def measure(row, spec, options):
    from collections import Counter
    from statistics import median

    ranks = Counter()
    milestones, gains, swaps = {}, [], []
    bosses = {c["Boss"]: Counter() for c in spec["Contracts"]}
    money = Counter()
    progress = []
    last = row["Start"]
    for event in row["Events"]:
        at, slot = event["At"], event["Slot"]
        if not last < at <= row["End"] or event["Rank"] != ranks[slot]:
            raise ValueError("Out of order progression")
        last = at
        stats = bosses[event["Boss"]]
        stats["attempts"] += 1
        if event["End"] != "clear":
            if event.get("Drop") or event.get("Item"):
                raise ValueError("Reward without a kill")
            continue
        stats["kills"] += 1
        stats["salvaged"] += event.get("Salvaged", False)
        if event.get("Drop", "").startswith("item.relic_"):
            stats["trophies"] += 1
        if "Item" not in event:
            continue
        item = event["Item"]
        paid = event.get("Exchange", False)
        if paid and not row["Protected"] or not paid and event.get("Drop") != item["item"].removesuffix("_perfect"):
            raise ValueError("Unaccounted item source")
        stats["exchanges" if paid else "natural"] += 1
        money["gold"] += event["Gold"]
        money["moon"] += event["Moon"]
        rank = 1 if item["item"].endswith("_t9") else 3 if item.get("perfect") else 2
        ranks[slot] = rank
        counts = [sum(v >= r for v in ranks.values()) for r in (1, 2, 3)]
        progress.append((at, counts))
        for key, count, goal in zip(("t9", "t10", "perfect"), counts, (9, 9, 3)):
            if count >= goal:
                milestones.setdefault(key, at/3600)
        result = economy.judge(event["Fights"], options)
        if result["effective"]:
            gains.append(at)
            stats["effective"] += 1
        swaps.append(dict(at=at/3600, slot=slot, boss=event["Boss"], item=item, exchange=paid,
                          effective=result["effective"], details=result["details"]))
    windows = []
    for lo, hi in zip(spec["Windows"], spec["Windows"][1:]):
        counts = next((v for t, v in reversed(progress) if t <= hi*3600), [0, 0, 0])
        windows.append(dict(start=lo, end=hi, t9=counts[0], t10=counts[1], perfect=counts[2],
                            effective=sum(lo*3600 < t <= hi*3600 for t in gains)))
    if row["Start"] > 20*3600 or row["End"] != 60*3600:
        raise ValueError("Incomplete 20–60 hour window")
    start = 20*3600
    late = [t for t in gains if t > start]
    gap = economy.gaps(start, row["End"], late, options["DrySeconds"])
    increments = cumulative(row["Events"], options)
    cumulative_gap = economy.gaps(start, row["End"], increments, options["DrySeconds"])
    final = row["Final"][spec["Trials"]:]
    for key in ("Gold", "Moon"):
        if (row["Start"+key]+sum(e["Income"+key] for e in row["Events"])-money[key.lower()] != row[key]
                or row[key] < 0):
            raise ValueError("Currency mismatch")
    return dict(profile=row["Profile"], seed=row["Seed"], family=row["Family"], start=row["Start"]/3600,
                milestones=milestones, windows=windows, bosses=bosses, swaps=swaps, gains=len(late),
                cumulativeGains=len(increments), cumulativeGap=cumulative_gap["longest"]/3600,
                longest=gap["longest"]/3600, tail=gap["tail"]/3600, dps=median(v["DPS"] for v in final),
                wins=sum(v["End"] == "clear" for v in final), spent=dict(money),
                recovered=dict(gold=row["Gold"]+money["gold"]-row["StartGold"],
                               moon=row["Moon"]+money["moon"]-row["StartMoon"]))


def summarize(rows, spec):
    from statistics import mean, median
    n = len(rows)
    result = dict(n=n, gains=sum(r["gains"] for r in rows), longest=economy.band(r["longest"] for r in rows),
                  cumulativeGap=economy.band(r["cumulativeGap"] for r in rows),
                  cumulativeGains=sum(r["cumulativeGains"] for r in rows),
                  tail=economy.band(r["tail"] for r in rows),
                  exchanges=sum(s["exchange"] for r in rows for s in r["swaps"]),
                  effectiveExchanges=sum(s["exchange"] and s["effective"] for r in rows for s in r["swaps"]),
                  milestones={k: economy.band(r["milestones"].get(k) for r in rows)
                              for k in ("t9", "t10", "perfect")}, windows=[], families={})
    for group in zip(*(r["windows"] for r in rows), strict=True):
        result["windows"].append(dict(end=group[0]["end"], zero=sum(not v["effective"] for v in group),
            **{k: mean(v[k] for v in group) for k in ("t9", "t10", "perfect", "effective")}))
    for family in spec["Paths"]:
        cohort = [r for r in rows if r["family"] == family]
        if cohort:
            result["families"][family] = dict(n=len(cohort), dps=median(r["dps"] for r in cohort),
                wins=sum(r["wins"] for r in cohort), gains=mean(r["gains"] for r in cohort))
    return result


def acceptance(arms, spec):
    checks = []
    def gate(label, value, low=None, high=None):
        checks.append(dict(label=label, value=value, low=low, high=high,
                           passed=value is not None and (low is None or value >= low) and (high is None or value <= high)))
    goals = spec["Gates"]
    s = arms["protected"]["summary"]
    b = {(r["profile"], r["seed"], r["family"]): r for r in arms["protected"]["rows"]}
    for k, hour, threshold, label in (("t9", 35, "MinT9By35", "35 小时 T9 九件率"),
                                     ("t10", 55, "MinT10By55", "55 小时 T10 九件率"),
                                     ("perfect", 60, "MinPerfectBy60", "60 小时极境三件率")):
        gate(label+"（%）", 100*sum(r["milestones"].get(k, 999) <= hour for r in b.values())/len(b), goals[threshold])
    # One late-game swap usually adds less than the 5% gate on its own, so the
    # acceptance gap measures accumulated gains against the last milestone.
    gate("20–60 小时最长累计提升空窗 P90（小时）", s["cumulativeGap"]["p90"], high=goals["MaxGapHours"])
    dps = [f["dps"] for f in s["families"].values()]
    gate("流派首领 DPS 中位数极差 / 最低值（%）",
         100*(max(dps)/min(dps)-1) if min(dps)>0 and len(dps)==len(spec["Paths"]) else None,
         high=goals["MaxDpsSpread"])
    gate("未击杀全部五位首领的人数", sum(any(not c["kills"] for c in r["bosses"].values()) for r in b.values()), high=0)
    baseline = run.read(HERE/"gates.json")
    gate("每种策略种子数", min(sum(r["profile"] == p for r in b.values()) for p in players.NAMES), baseline["minSeeds"])
    gate("每种遭遇配对数", spec["Trials"], baseline["minTrials"])
    return checks


def report(raw, spec):
    options = dict(run.read(HERE/"economy.json"), Trials=spec["Trials"])
    arms = {}
    for key, paid in (("natural", False), ("protected", True)):
        rows = [measure(r, spec, options) for r in raw if r["Protected"] == paid]
        arms[key] = dict(rows=rows, summary=summarize(rows, spec))
    def index(rows):
        result = {(r["profile"], r["seed"], r["family"]): r for r in rows}
        if len(result) != len(rows):
            raise ValueError("Duplicate campaign")
        return result
    a, b = [index(v["rows"]) for v in arms.values()]
    if not a or a.keys() != b.keys():
        raise ValueError("Unpaired campaigns")
    pairs = []
    for k, x in a.items():
        y = b[k]
        if x["start"] != y["start"]:
            raise ValueError("Unpaired cap times")
        pairs.append(dict(profile=k[0], seed=k[1], family=k[2], gains=y["gains"]-x["gains"],
                          gap=y["longest"]-x["longest"], rescued="t10" in y["milestones"] and "t10" not in x["milestones"]))
    return dict(arms=arms, pairs=pairs, checks=acceptance(arms, spec), design=spec)


def publish(out, data):
    from html import escape
    from collections import Counter
    reforge.save(out/"report.json", data)
    def fmt(x):
        if x is None:
            return "—"
        return f"{x:.2f}" if isinstance(x, float) else escape(str(x))
    def table(head, rows):
        return '<div><table><thead><tr>'+''.join(f'<th>{h}</th>' for h in head.split())+'</tr></thead><tbody>'+''.join(
            '<tr>'+''.join(f'<td>{fmt(v)}</td>' for v in row)+'</tr>' for row in rows)+'</tbody></table></div>'
    labels = {i: v["display_name"] for folder in ("maps", "monsters") for i,v in run.records(folder).items()}
    labels.update({"set."+f["id"]: f["name"] for f in run.read(HERE/"legacy.json")["Families"]})
    groups = [("纯掉落",data["arms"]["natural"]), ("开放兑换",data["arms"]["protected"])]
    rows = []
    for name, group in groups:
        s = group["summary"]
        rows.append([name,s["n"],s["gains"],s["longest"]["p50"],s["longest"]["p90"],s["exchanges"],
                     s["effectiveExchanges"],*[f'{v["n"]}/{s["n"]} · {fmt(v["p50"])}' for v in s["milestones"].values()]])
    html = table("组别 人数 单次有效提升 单次空窗P50 单次空窗P90 兑换 兑换后单次有效 T9九件 T10九件 极境三件", rows)
    html += "<h2>累计提升里程碑与空窗验收</h2><p>以第 20 小时后的首次换装前状态为起点，沿用同一批怪群和首领战种子；相对上一个里程碑达到同样的实战判定（5% 提速或 5 点余血，双遭遇不漏胜）才记为累计达标并更新起点。最长累计提升空窗 P90 为空窗验收口径；极境阶段单件换装增量常低于单次门槛，单次有效提升与单次空窗保留作诊断。</p>"
    html += table("组别 累计达标次数 累计空窗P50 累计空窗P90",
                  [[name, g["summary"]["cumulativeGains"], g["summary"]["cumulativeGap"]["p50"],
                    g["summary"]["cumulativeGap"]["p90"]] for name,g in groups])
    html += "<h2>每十小时的成长</h2><p>装备数量取区间结束时的人均值。T9 和 T10 均包含更高档装备。有效提升按单次口径统计。</p>"
    html += table("组别 开局小时 T9及以上 T10及以上 极境 人均单次有效提升 单次零提升人数",
                  [[n,f'{w["end"]-10}–{w["end"]}',w["t9"],w["t10"],w["perfect"],w["effective"],w["zero"]]
                   for n, g in groups for w in g["summary"]["windows"]])
    html += "<h2>逐次换装时间线</h2><p>每格十小时。金色长线代表有效提升，灰色短线代表其他换装。圆点代表兑换。悬停可查看装备与词缀。</p>"
    affixes = run.records("affixes")
    for name, group in groups:
        html += f'<h3>{name}</h3><div><section><aside>策略 · 种子 · 流派</aside><header>20 h<span>30 h</span><span>40 h</span><span>50 h</span>60 h</header>'
        for r in group["rows"]:
            html += f'<aside>{players.NAMES[r["profile"]]} · {r["seed"]} · {labels[r["family"]]}</aside><article>'
            for swap in r["swaps"]:
                if swap["at"] <= 20:
                    continue
                item = swap["item"]
                title = f'{swap["at"]:.2f} h · {data["items"][item["item"]]} · ' + " / ".join(
                    affixes[a["id"]]["display_name"]+" +"+str(a["value"]) for a in item["affixes"])
                kind = ("gain" if swap["effective"] else "")+(" paid" if swap["exchange"] else "")
                html += f'<i title="{escape(title)}" class="{kind}" style="left:{(swap["at"]-20)*2.5:.3f}%"></i>'
            html += '</article>'
        html += '</section></div>'
    html += "<h2>流派表现</h2><p>每个角色先取最终挑战月主的 DPS 中位数，再按流派取中位数。实际配装、操作策略和运气都会影响结果。</p>"
    html += table("组别 流派 人数 月主DPS 胜场 人均有效提升",
                  [[n,labels[k],v["n"],v["dps"],v["wins"],v["gains"]] for n,g in groups
                   for k,v in g["summary"]["families"].items()])
    html += "<h2>地图与首领价值</h2><p>统计满级到第 60 小时。原专属指旧首领遗珍的掉落次数。契约战利品按实际穿戴计。</p>"
    rows = []
    for name, g in groups:
        for c in data["design"]["Contracts"]:
            stats = sum((Counter(r["bosses"][c["Boss"]]) for r in g["rows"]), Counter())
            rows.append([name,labels[c["Map"]],labels[c["Boss"]],*[stats[k] for k in
                         ("attempts","kills","trophies","salvaged","natural","exchanges","effective")]])
    html += table("组别 地图 首领 挑战 击杀 原专属 回收 自然穿戴 兑换穿戴 实战有效",rows)
    html += "<h2>角色对照与回收账本</h2><p>变化为开放兑换减纯掉落，单次空窗变化为负表示缩短。收支仅统计满级后的契约活动。</p>"
    paid = {(r["profile"],r["seed"]):r for r in groups[1][1]["rows"]}
    rows = []
    for p in data["pairs"]:
        r = paid[p["profile"],p["seed"]]
        rows.append([players.NAMES[p["profile"]],p["seed"],labels[p["family"]],r["start"],p["gains"],p["gap"],r["longest"],r["cumulativeGap"],
                     r["recovered"]["gold"],r["spent"].get("gold",0),r["recovered"]["moon"],r["spent"].get("moon",0)])
    html += table("策略 种子 流派 满级小时 提升次数变化 单次空窗变化 单次空窗 累计空窗（验收） 回收金币 支出金币 回收月华 支出月华",rows)
    html += "<h2>开放兑换组验收</h2>"+table("指标 实测 下限 上限 结果",[[c["label"],c["value"],c["low"],c["high"],
                            "通过" if c["passed"] else "未通过"] for c in data["checks"]])
    template = (HERE/"endgame.html").read_text(encoding="utf-8")
    (out/"index.html").write_text(template.replace("__REPORT__", html), encoding="utf-8")
    print(sum(c["passed"] for c in data["checks"]), "/", len(data["checks"]), out/"index.html")


def signature(world, cfg):
    digest = hashlib.sha256(run.compiler.json_bytes(cfg))
    digest.update((run.ROOT/"apps/server/endgame_test.go").read_bytes())
    return dict(engine=reforge.engine_version(), content=world["content_version"], simulation=digest.hexdigest())


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--go", default="go")
    parser.add_argument("--out", type=Path, default=run.ROOT/"build/balance/endgame")
    parser.add_argument("--campaign", type=Path)
    parser.add_argument("--design", type=Path, default=HERE/"endgame.json")
    parser.add_argument("--runs", type=int, default=3)
    parser.add_argument("--source-trials", type=int, default=1)
    parser.add_argument("--parallel", type=int, default=9)
    parser.add_argument("--strict", action="store_true")
    parser.add_argument("--replay", action="store_true")
    args = parser.parse_args()
    if args.parallel < 1:
        parser.error("Invalid parallelism")
    spec = run.read(args.design)
    shared = args.out.parent/"legacy/exchange/campaign.json"
    cache = args.campaign or (shared if shared.exists() and args.runs == 3 and args.source_trials == 1
                              else args.out/"campaign.json")
    if args.replay and not cache.exists():
        parser.error("Missing cap campaign")
    world, cfg = prepare(spec, cache, args)
    args.out.mkdir(parents=True, exist_ok=True)
    sig = signature(world, cfg)
    path = args.out/"hunts.json"
    if args.replay:
        saved = run.read(path)
        if saved.get("signature") != sig:
            raise ValueError("Stale hunts. Regenerate without --replay")
        raw = saved["rows"]
    else:
        raw = players.server_test(world, cfg, args.go, args.parallel, "TestEndgameHunts", "HUNT_WORLD")
        reforge.save(path, dict(signature=sig, rows=raw))
    if len(raw) != 2*len(cfg["Samples"]):
        raise ValueError("Missing arm")
    data = report(raw, spec)
    items = world["growth"][cfg["Players"]["Home"]]["items"]
    data["items"] = {i: items[i]["display_name"] for plans in cfg["Targets"].values()
                     for part in plans for i in part["Items"]}
    publish(args.out, dict(data, signature=sig))
    if args.strict and not all(c["passed"] for c in data["checks"]):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
