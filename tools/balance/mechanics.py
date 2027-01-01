"""Paired on/off fights for experimental set mechanics on saved endgame states."""
import argparse
import copy
import json
import statistics
from collections import Counter
from pathlib import Path

import endgame
import players
import reforge
import run

HERE = players.HERE
SLOTS = ("weapon", "armor", "helmet", "belt", "boots", "necklace", "ring_1", "bracelet_1", "medal")
EFFECT_PARAMS = {
    "crit_pursuit": {"crits": (2, 10), "window_ticks": (10, 400), "percent": (10, 300)},
    "night_retort": {"hits": (2, 10), "percent": (20, 300), "heal_percent": (1, 20)},
    "tide_surge": {"window_ticks": (20, 400), "haste_percent": (10, 200), "refund_percent": (1, 100)},
}
EFFECT_REASON = {"crit_pursuit": "crit_pursuit", "night_retort": "night_retort"}


def validate_encounters(encounters, world):
    if not isinstance(encounters, list) or not 1 <= len(encounters) <= 8:
        raise ValueError("Encounters must be a non-empty list")
    names = set()
    for enc in encounters:
        if (not isinstance(enc, dict) or set(enc) != {"Name", "Map", "Monsters"}
                or not isinstance(enc["Name"], str) or not enc["Name"] or enc["Name"] in names):
            raise ValueError("Encounter names must be unique")
        names.add(enc["Name"])
        if enc["Map"] not in world["atlas"]["maps"]:
            raise ValueError(f"Unknown map {enc['Map']}")
        monsters = world["combat"][enc["Map"]]["monsters"]
        if not isinstance(enc["Monsters"], list) or not 1 <= len(enc["Monsters"]) <= 3:
            raise ValueError(f"{enc['Name']}: need 1..3 monsters")
        for m in enc["Monsters"]:
            if (not isinstance(m, dict) or set(m) != {"Monster", "HP", "Damage"} or m["Monster"] not in monsters
                    or any(type(m[k]) is not int or not 0 < m[k] <= 10_000_000 for k in ("HP", "Damage"))):
                raise ValueError(f"{enc['Name']}: invalid monster override {m}")


def validate(spec, legacy, world):
    if set(spec) != {"Trials", "Seconds", "Encounters", "Experiments"}:
        raise ValueError("Unexpected mechanics config keys")
    if type(spec["Trials"]) is not int or not 1 <= spec["Trials"] <= 20:
        raise ValueError("Trials must be 1..20")
    if type(spec["Seconds"]) is not int or not 10 <= spec["Seconds"] <= 600:
        raise ValueError("Seconds must be 10..600")
    validate_encounters(spec["Encounters"], world)
    families = {"set." + f["id"]: f for f in legacy["Families"]}
    experiments = spec["Experiments"]
    if not isinstance(experiments, list) or not 1 <= len(experiments) <= 8:
        raise ValueError("Experiments must be a non-empty list")
    labels, used = set(), set()
    for exp in experiments:
        if (not isinstance(exp, dict) or set(exp) != {"Name", "Family", "Effect"}
                or not isinstance(exp["Name"], str) or not exp["Name"] or exp["Name"] in labels):
            raise ValueError("Invalid experiment")
        labels.add(exp["Name"])
        family = exp["Family"]
        if family not in families or family in used:
            raise ValueError(f"Unknown or duplicate family {family}")
        used.add(family)
        effect = exp["Effect"]
        if (not isinstance(effect, dict) or not {"pieces", "effect", "effect_params"} <= set(effect)
                or set(effect) - {"pieces", "effect", "effect_params", "replaces"}):
            raise ValueError(f"{exp['Name']}: invalid effect keys")
        name = effect["effect"]
        if name not in EFFECT_PARAMS:
            raise ValueError(f"Unsupported effect {name}")
        ranges = EFFECT_PARAMS[name]
        p = effect["effect_params"]
        if (type(effect["pieces"]) is not int or not 1 <= effect["pieces"] <= 9
                or not isinstance(p, dict) or set(p) != set(ranges)
                or any(type(v) is not int for v in p.values())
                or any(not lo <= p[k] <= hi for k, (lo, hi) in ranges.items())):
            raise ValueError(f"{exp['Name']}: invalid {name} parameters")
        if "replaces" in effect and (not isinstance(effect["replaces"], str) or not effect["replaces"]):
            raise ValueError(f"{exp['Name']}: invalid replaces")
        rule = next((b for b in families[family]["bonuses"] if b["pieces"] == effect["pieces"]), None)
        if rule is None:
            raise ValueError(f"{exp['Name']}: no legacy threshold at {effect['pieces']} pieces")
        if "replaces" in effect:
            if rule.get("effect") != effect["replaces"]:
                raise ValueError(f"{exp['Name']}: threshold effect is {rule.get('effect')!r}, not {effect['replaces']!r}")
        elif "effect" in rule:
            raise ValueError(f"{exp['Name']}: threshold already carries {rule['effect']}; declare replaces")


def load_base(design_path=HERE/"reforge.json"):
    scenario = run.read(HERE/"embermoon.json")
    world, maps = run.compile_input(scenario, world=True)
    base = run.read(HERE/"legacy.json")
    end = run.read(HERE/"endgame.json")
    design = run.read(design_path)
    expansion, _ = endgame.extend(world, base, end)
    return dict(scenario=scenario, world=world, maps=maps, base=base, end=end, design=design, expansion=expansion)


def apply_experiment(expansion, experiment):
    effect, family = experiment["Effect"], experiment["Family"]
    if family not in expansion["sets"]:
        raise ValueError(f"Family {family} has no legacy set")
    rule = next((b for b in expansion["sets"][family]["bonuses"] if b["pieces"] == effect["pieces"]), None)
    if rule is None:
        raise ValueError("Effect threshold missing")
    if "replaces" in effect:
        if rule.get("effect") != effect["replaces"]:
            raise ValueError("Effect threshold does not carry the declared replaced mechanic")
    elif "effect" in rule:
        raise ValueError("Effect threshold already carries a mechanic; declare replaces")
    rule["effect"] = effect["effect"]
    rule["effect_params"] = dict(effect["effect_params"])


def compile_world(ctx, expansion):
    return reforge.apply(ctx["world"], ctx["scenario"], ctx["design"], expansion)


def build_worlds(ctx, experiment):
    off_exp = copy.deepcopy(ctx["expansion"])
    on_exp = copy.deepcopy(ctx["expansion"])
    apply_experiment(on_exp, experiment)
    off = compile_world(ctx, off_exp)
    on = compile_world(ctx, on_exp)
    if on["content_version"] == off["content_version"]:
        raise ValueError("Effect toggle did not change compiled content")
    return ctx["maps"], on, off


def build_combined_world(ctx, experiments, extra_items=None):
    exp = copy.deepcopy(ctx["expansion"])
    for experiment in experiments:
        apply_experiment(exp, experiment)
    if extra_items:
        exp["items"].update(copy.deepcopy(extra_items))
    return compile_world(ctx, exp)


def load_sources(campaign_path, hunts_path):
    campaign = run.read(campaign_path)
    hunts = run.read(hunts_path)
    caps = {(s["Profile"], s["Seed"], s["Family"]): next(c for c in s["Checkpoints"] if c["Threshold"] == 26)
            for s in campaign["samples"]}
    return caps, [row for row in hunts["rows"] if row.get("Protected")]


def reconstruct_state(caps, row):
    key = (row["Profile"], row["Seed"], row["Family"])
    if key not in caps:
        raise ValueError(f"Campaign has no cap snapshot for {key}")
    state = copy.deepcopy(caps[key]["State"])
    last = {}
    for event in row["Events"]:
        if event.get("Item"):
            last[event["Slot"]] = event["Item"]
    if set(last) != set(SLOTS):
        raise ValueError(f"{key}: incomplete final loadout")
    bag = {it["id"]: it for it in state["bag"]}
    for slot in SLOTS:
        item = last[slot]
        if item["id"] in bag and bag[item["id"]] != item:
            raise ValueError("Bag instance id collision")
        if item["id"] not in bag:
            state["bag"].append(item)
            bag[item["id"]] = item
        state["equipment"][slot] = item["id"]
    state["equipped"] = state["equipment"]["weapon"]
    if len(state["bag"]) > state["bag_capacity"]:
        raise ValueError(f"{key}: reconstructed bag over capacity")
    return state, last


def load_samples(experiment, sources, world):
    caps, rows = sources
    home = run.read(HERE/"players.json")["Home"]
    items = world["growth"][home]["items"]
    family, need = experiment["Family"], experiment["Effect"]["pieces"]
    samples = []
    for row in rows:
        if row["Family"] != family:
            continue
        state, last = reconstruct_state(caps, row)
        pieces = sum(1 for slot in SLOTS if items[last[slot]["item"]].get("set_id") == family)
        if pieces < need:
            raise ValueError(f"{row['Profile']}/{row['Seed']}: only {pieces} {family} pieces, effect needs {need}")
        samples.append(dict(Profile=row["Profile"], Family=family, Label="", Seed=row["Seed"], State=state))
    if not samples:
        raise ValueError("No protected samples for this family")
    return samples


def run_arm(world, data, go, parallel):
    raw = players.server_test(world, data, go, parallel, "TestMechanicLab", "MECH_WORLD")
    if len(raw) != len(data["Samples"]) * len(data["Encounters"]) * data["Trials"]:
        raise ValueError("Missing mechanic fight")
    return raw


def index(raw):
    result = {}
    for r in raw:
        key = (r["Profile"], r["Seed"], r["Family"], r["Encounter"], r["Trial"], r.get("Label", ""))
        if key in result:
            raise ValueError(f"Duplicate fight {key}")
        result[key] = r
    return result


def band(values):
    values = [v for v in values if v is not None]
    if not values:
        return dict(n=0, mean=None, p50=None)
    return dict(n=len(values), mean=statistics.mean(values), p50=statistics.median(values))


def arm_stats(fights, reason=None):
    n = len(fights)
    secs = [f["Seconds"] for f in fights]
    clear = [f for f in fights if f["End"] == "clear"]
    casts = Counter()
    for f in fights:
        casts.update(f.get("Casts") or {})
    dealt = sum(f["DPS"] * f["Seconds"] for f in fights)
    trigger_counts = [(f.get("Triggers") or {}).get(reason, 0) if reason else 0 for f in fights]
    trigger_damage = sum((f.get("TriggerDamage") or {}).get(reason, 0) for f in fights) if reason else 0
    return dict(
        fights=n, wins=sum(f["End"] == "clear" for f in fights),
        deaths=sum(f["End"] == "death" for f in fights), timeouts=sum(f["End"] == "timeout" for f in fights),
        win_rate=100 * len(clear) / n,
        dps=band([f["DPS"] for f in fights]), seconds=band(secs), hp=band([f["HP"] for f in clear]),
        healed=band([f.get("Healed", 0) for f in fights]), incoming=band([f.get("Incoming", 0) for f in fights]),
        hits_taken=band([f.get("HitsTaken", 0) for f in fights]),
        triggers=band(trigger_counts),
        trigger_rate=100 * sum(v > 0 for v in trigger_counts) / n if reason else None,
        trigger_damage=trigger_damage if reason else None,
        trigger_share=100 * trigger_damage / dealt if reason and dealt else None,
        crit_rate=100 * sum(f.get("Crits", 0) for f in fights) / max(1, sum(f.get("Hits", 0) for f in fights)),
        hits=band([f.get("Hits", 0) for f in fights]), crits=band([f.get("Crits", 0) for f in fights]),
        swings=band([f.get("Swings", 0) for f in fights]), moonlights=band([f.get("Moonlights", 0) for f in fights]),
        casts={k: v / n for k, v in casts.items()}, casts_per_fight=sum(casts.values()) / n,
        casts_per_second=sum(casts.values()) / sum(secs) if sum(secs) else None,
    )


def block_stats(rows, reason=None):
    if not rows:
        return None
    on = arm_stats([p["on"] for p in rows], reason)
    off = arm_stats([p["off"] for p in rows], reason)
    both = [p for p in rows if p["on"]["End"] == p["off"]["End"] == "clear"]
    return dict(
        fights=len(rows), on=on, off=off,
        both_win=len(both),
        both_lose=sum(p["on"]["End"] != "clear" and p["off"]["End"] != "clear" for p in rows),
        rescued=sum(p["rescued"] > 0 for p in rows), lost=sum(p["rescued"] < 0 for p in rows),
        hp_delta=band([p["hp_delta"] for p in rows]),
        dps_gain=band([100 * (p["on"]["DPS"] / p["off"]["DPS"] - 1) for p in both if p["off"]["DPS"]]),
        time_saved=band([100 * (p["off"]["Seconds"] - p["on"]["Seconds"]) / p["off"]["Seconds"] for p in both]),
        seconds_saved=band([p["off"]["Seconds"] - p["on"]["Seconds"] for p in both]),
    )


def paired(on, off):
    keys = set(on) & set(off)
    if len(keys) != len(on) or len(keys) != len(off):
        raise ValueError("Unpaired mechanic fights")
    if any(on[k]["Budget"] != off[k]["Budget"] for k in keys):
        raise ValueError("Budget differs between arms")
    rows = []
    for k in sorted(keys, key=lambda x: (x[3], x[0], x[1], x[4], x[5])):
        a, b = off[k], on[k]
        rows.append(dict(encounter=k[3], profile=k[0], seed=k[1], trial=k[4], label=k[5],
                         off=a, on=b, dps_delta=100 * (b["DPS"] / a["DPS"] - 1) if a["DPS"] else None,
                         seconds_delta=100 * (a["Seconds"] - b["Seconds"]) / a["Seconds"] if a["Seconds"] and a["End"] == b["End"] == "clear" else None,
                         hp_delta=b["HP"] - a["HP"],
                         rescued=int(b["End"] == "clear") - int(a["End"] == "clear")))
    return rows


def summarize(pairs, profiles, order=None, reason=None):
    result = {}
    for enc in order or sorted({p["encounter"] for p in pairs}):
        group = [p for p in pairs if p["encounter"] == enc]
        result[enc] = dict(**block_stats(group, reason),
                           profiles={name: block_stats([p for p in group if p["profile"] == name], reason) for name in profiles})
    return result


def fmt(x, digits=2):
    if x is None:
        return "—"
    if isinstance(x, float):
        return f"{x:.{digits}f}"
    return str(x)


def table(head, body):
    return ("<div><table><thead><tr>" + "".join(f"<th>{h}</th>" for h in head)
            + "</tr></thead><tbody>" + "".join("<tr>" + "".join(f"<td>{fmt(v)}</td>" for v in r) + "</tr>" for r in body)
            + "</tbody></table></div>")


def effect_text(effect):
    p, name = effect["effect_params"], effect["effect"]
    if name == "crit_pursuit":
        return (f"{p['crits']} 次连续暴击（相邻间隔 ≤ {p['window_ticks']} tick = {p['window_ticks'] / 20:g} 秒）触发一次追击，"
                f"伤害为角色攻击的 {p['percent']}%；暴击击杀仍计入连击，触发时若原目标已倒下，追击转向角色索敌范围内最近的存活敌人。")
    if name == "night_retort":
        return (f"每次受到怪物伤害累计 1 层守誓（无论伤害高低），叠满 {p['hits']} 层后对索敌范围内最近的存活敌人反击，"
                f"造成攻击 {p['percent']}% 的伤害并回复最大生命的 {p['heal_percent']}%；"
                "范围内没有存活敌人时满层等待下一次受击。")
    if name == "tide_surge":
        return (f"月辉解放后返还 {p['refund_percent']}% 已消耗月华，并在接下来 {p['window_ticks']} tick = {p['window_ticks'] / 20:g} 秒内"
                f"使技能冷却恢复速度 +{p['haste_percent']}%（每 tick 额外推进冷却，零头累计）。")
    return name


def arm_note(experiment):
    effect = experiment["Effect"]
    if "replaces" not in effect:
        return f"关 = 不挂载该机制的原候选套装；开 = {effect['pieces']} 件阈值并列挂载该机制。"
    refund = effect["effect_params"].get("refund_percent")
    return (f"关 = 现有 `{effect['replaces']}` 机制；开 = 在该阈值替换为 `{effect['effect']}`，"
            f"两臂都保留 {refund}% 月华返还，唯一差异是新增的冷却加速窗口。")


def overview_table(summary, reason):
    body = []
    for enc in summary:
        s = summary[enc]
        for who, key in (("关", "off"), ("开", "on")):
            a = s[key]
            body.append([enc, who, a["fights"], a["wins"], fmt(a["win_rate"], 1),
                         fmt(a["dps"]["p50"], 0), fmt(a["dps"]["mean"], 0),
                         fmt(a["seconds"]["p50"], 2), fmt(a["seconds"]["mean"], 2), fmt(a["hp"]["p50"], 1),
                         fmt(a["healed"]["mean"], 0) if a["healed"]["n"] else "—",
                         fmt(a["hits_taken"]["mean"], 2) if a["hits_taken"]["n"] else "—",
                         fmt(a["triggers"]["mean"], 2) if reason else "—",
                         fmt(a["trigger_rate"], 1) if reason else "—",
                         fmt(a["trigger_share"], 2) if reason else "—",
                         fmt(a["crit_rate"], 1), fmt(a["moonlights"]["mean"], 2), fmt(a["casts_per_fight"], 2)])
    html = table(["遭遇", "组别", "场数", "胜场", "胜率%", "DPS中位", "DPS均值", "时长中位s", "时长均值s",
                  "余血中位%", "治疗均值", "受击/场", "机制触发/场", "触发率%", "触发伤害%", "暴击率%", "月辉解放/场", "施法/场"], body)
    html += ('<p class="note">余血中位只统计获胜场；治疗均值为每场实际回复量；触发率 = 至少触发一次机制伤害事件的场次占比；'
             '触发伤害% = 机制伤害事件总量 / 本场总有效伤害；没有伤害型触发事件的机制显示 —。</p>')
    return html


def paired_table(summary):
    body = []
    for enc, s in summary.items():
        body.append([enc, s["fights"], s["both_win"], s["both_lose"], s["rescued"], s["lost"],
                     fmt(s["hp_delta"]["mean"], 1), fmt(s["hp_delta"]["p50"], 1),
                     fmt(s["dps_gain"]["p50"], 2), fmt(s["dps_gain"]["mean"], 2),
                     fmt(s["time_saved"]["p50"], 2), fmt(s["time_saved"]["mean"], 2), fmt(s["seconds_saved"]["mean"], 2)])
    html = table(["遭遇", "配对数", "双胜", "同负", "救援", "丢失", "余血差均值", "余血差中位",
                  "DPS提升%中位", "DPS提升%均值", "节时%中位", "节时%均值", "平均节时s"], body)
    html += ('<p class="note">救援 = 关败开胜的配对；丢失 = 关胜开败；DPS提升与节时只统计双胜配对，'
             '其余指标覆盖全部配对（阵亡场余血记 0）。</p>')
    return html


def profiles_table(summary, reason):
    body = []
    for enc in summary:
        for name, b in summary[enc]["profiles"].items():
            if not b:
                continue
            body.append([enc, players.NAMES.get(name, name), b["fights"],
                         fmt(b["off"]["win_rate"], 0), fmt(b["on"]["win_rate"], 0),
                         fmt(b["off"]["dps"]["p50"], 0), fmt(b["on"]["dps"]["p50"], 0), fmt(b["dps_gain"]["p50"], 2),
                         fmt(b["off"]["seconds"]["p50"], 2), fmt(b["on"]["seconds"]["p50"], 2), fmt(b["time_saved"]["p50"], 2),
                         fmt(b["off"]["hp"]["p50"], 1), fmt(b["on"]["hp"]["p50"], 1), fmt(b["hp_delta"]["mean"], 1),
                         fmt(b["on"]["triggers"]["mean"], 2) if reason else "—",
                         fmt(b["on"]["trigger_share"], 2) if reason else "—"])
    return table(["遭遇", "策略", "场数", "胜率关%", "胜率开%", "DPS关中位", "DPS开中位", "DPS提升%中位",
                  "时长关中位s", "时长开中位s", "节时%中位", "余血关中位%", "余血开中位%", "余血差均值",
                  "机制触发/场", "触发伤害%"], body)


def skill_table(summary, labels):
    body = []
    for enc, s in summary.items():
        on, off = s["on"], s["off"]
        for skill in sorted(set(on["casts"]) | set(off["casts"])):
            a, b = off["casts"].get(skill, 0), on["casts"].get(skill, 0)
            body.append([enc, labels.get(skill, skill), fmt(a, 2), fmt(b, 2), fmt(b - a, 2)])
        for label, key in (("普攻挥击", "swings"), ("月辉解放", "moonlights")):
            a, b = off[key]["mean"], on[key]["mean"]
            body.append([enc, label, fmt(a, 2), fmt(b, 2), fmt(b - a, 2)])
        a, b = off["casts_per_fight"], on["casts_per_fight"]
        body.append([enc, "合计施法", fmt(a, 2), fmt(b, 2), fmt(b - a, 2)])
    return table(["遭遇", "技能", "关（次/场）", "开（次/场）", "差值（开−关）"], body)


def publish(out, spec, results):
    families = {"set." + f["id"]: f["name"] for f in run.read(HERE/"legacy.json")["Families"]}
    labels = {sid: d.get("display_name", sid) for sid, d in run.records("skills").items()}
    report = dict(config=spec, experiments=[
        dict(name=r["experiment"]["Name"], family=r["experiment"]["Family"], effect=r["experiment"]["Effect"],
             samples=len(r["samples"]), fights=len(r["pairs"]), summary=r["summary"], raw=r["runs"])
        for r in results])
    (out / "report.json").write_text(json.dumps(report, ensure_ascii=False, allow_nan=False), encoding="utf-8")

    html = "<h2>三流派机制对照总表（效果关 → 开）</h2>"
    body = []
    for r in results:
        exp = r["experiment"]
        reason = EFFECT_REASON.get(exp["Effect"]["effect"])
        fam = families.get(exp["Family"], exp["Family"])
        for enc, s in r["summary"].items():
            on, off = s["on"], s["off"]
            body.append([fam, exp["Effect"]["effect"], enc, f'{off["wins"]} → {on["wins"]} / {s["fights"]}',
                         fmt(s["hp_delta"]["mean"], 1),
                         f'{fmt(s["dps_gain"]["p50"], 2)} / {fmt(s["dps_gain"]["mean"], 2)}',
                         f'{fmt(s["time_saved"]["p50"], 2)} / {fmt(s["time_saved"]["mean"], 2)}',
                         "—" if not reason else f'{fmt(off["triggers"]["mean"], 2)} → {fmt(on["triggers"]["mean"], 2)}',
                         fmt(on["trigger_share"], 2) if reason else "—",
                         f'{fmt(off["casts_per_fight"], 2)} → {fmt(on["casts_per_fight"], 2)}',
                         f'{fmt(off["moonlights"]["mean"], 2)} → {fmt(on["moonlights"]["mean"], 2)}'])
    html += table(["流派", "机制", "遭遇", "胜场 关→开", "余血差均值", "DPS提升% 中位/均值", "节时% 中位/均值",
                   "机制触发/场 关→开", "触发伤害%", "施法/场 关→开", "月辉解放/场 关→开"], body)
    html += '<p class="note">所有数值均为同一批终局角色的同种子配对结果；分遭遇、分策略、技能频率与规则细节见下文各节。</p>'

    for r in results:
        exp = r["experiment"]
        effect, summary = exp["Effect"], r["summary"]
        fam = families.get(exp["Family"], exp["Family"])
        reason = EFFECT_REASON.get(effect["effect"])
        html += f'<h2>{exp["Name"]}（{fam} · {effect["effect"]} · {effect["pieces"]} 件阈值）</h2>'
        html += f'<p class="rule">{effect_text(effect)}<br>{arm_note(exp)}</p>'
        html += "<h3>总览（效果关 / 开）</h3>" + overview_table(summary, reason)
        html += "<h3>配对差值（开 − 关）</h3>" + paired_table(summary)
        html += "<h3>分策略（效果关 → 开）</h3>" + profiles_table(summary, reason)
        html += "<h3>技能使用频率（每场平均，效果关 → 开）</h3>" + skill_table(summary, labels)
        html += (f'<p class="note">样本：开放兑换组 {len(r["samples"])} 名{fam}角色的 60 小时终局真实状态'
                 f'（九件契约装 + 副戒/副腕旅程装，{fam}套装满 {effect["pieces"]} 件）。每名角色每个遭遇 '
                 f'{spec["Trials"]} 场（种子 = 终局种子 + 场次 × 10000019），共 {len(r["pairs"])} 对。</p>')

    timeline = "、".join(
        f"{e['Name']}（" + "、".join(f"{m['Monster'].split('.')[-1]} {m['HP']} 血 / {m['Damage']} 攻" for m in e["Monsters"]) + "）"
        for e in spec["Encounters"])
    html += ("<h2>通用方法</h2>"
             f"<p>两臂世界除实验机制外完全一致：同一角色、同一装备与属性预算、同一战斗种子。"
             f"单场上限 {spec['Seconds']} 秒，消灭全部怪物即胜，角色倒下即败。遭遇：{timeline}。"
             "DPS = 对怪物造成的有效伤害 / 战斗秒数；余血 = 结束时生命百分比（阵亡为 0）。"
             "带暴击或概率判定的机制会消耗同一随机流，使两臂后续随机序列不同步，因此小样本的胜负差含随机噪声，"
             "应结合余血差、DPS 提升、机制触发与分策略分布一起看。以上机制只写入实验编译世界，正式内容未改动。</p>")
    template = (HERE / "mechanics.html").read_text(encoding="utf-8")
    (out / "index.html").write_text(template.replace("__REPORT__", html), encoding="utf-8")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--config", type=Path, default=HERE / "mechanics.json")
    parser.add_argument("--campaign", type=Path, default=run.ROOT / "build/balance/endgame-validation-redwake/campaign.json")
    parser.add_argument("--hunts", type=Path, default=run.ROOT / "build/balance/endgame-validation-redwake/hunts.json")
    parser.add_argument("--out", type=Path, default=run.ROOT / "build/balance/mechanics")
    parser.add_argument("--go", default="go")
    parser.add_argument("--parallel", type=int, default=9)
    args = parser.parse_args()
    if args.parallel < 1:
        parser.error("Invalid parallelism")
    spec = run.read(args.config)
    ctx = load_base()
    validate(spec, ctx["base"], ctx["world"])
    sources = load_sources(args.campaign, args.hunts)
    cfg = run.read(HERE / "players.json")
    profiles = [p["Name"] for p in cfg["Profiles"]]
    prices = run.read(HERE / "builds.json")["Prices"]
    order = [e["Name"] for e in spec["Encounters"]]
    results = []
    for experiment in spec["Experiments"]:
        maps, on, off = build_worlds(ctx, experiment)
        samples = load_samples(experiment, sources, on)
        world_cfg = dict(cfg, Maps=maps + [cfg["Home"]])
        data = dict(Players=world_cfg, Samples=samples, Encounters=spec["Encounters"], Trials=spec["Trials"],
                    Seconds=spec["Seconds"], Prices=prices)
        off_raw = run_arm(off, data, args.go, args.parallel)
        on_raw = run_arm(on, data, args.go, args.parallel)
        pairs = paired(index(on_raw), index(off_raw))
        reason = EFFECT_REASON.get(experiment["Effect"]["effect"])
        summary = summarize(pairs, profiles, order, reason)
        results.append(dict(experiment=experiment, samples=samples, pairs=pairs, summary=summary,
                            runs=dict(off=off_raw, on=on_raw)))
        print(experiment["Name"], len(samples), "角色", len(pairs), "对战斗")
    args.out.mkdir(parents=True, exist_ok=True)
    publish(args.out, spec, results)
    print(args.out / "index.html")


if __name__ == "__main__":
    main()
