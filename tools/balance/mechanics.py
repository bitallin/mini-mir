"""Paired on/off fights for one experimental set mechanic on saved endgame states."""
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


def validate(spec, legacy, world):
    keys = {"Family", "Effect", "Trials", "Seconds", "Encounters"}
    if set(spec) != keys:
        raise ValueError("Unexpected mechanics config keys")
    family = spec["Family"]
    if family not in {"set." + f["id"] for f in legacy["Families"]}:
        raise ValueError(f"Unknown family {family}")
    effect = spec["Effect"]
    if set(effect) != {"pieces", "effect", "effect_params"} or effect["effect"] != "crit_pursuit":
        raise ValueError("Only crit_pursuit is supported")
    p = effect["effect_params"]
    if (type(effect["pieces"]) is not int or not 1 <= effect["pieces"] <= 9
            or set(p) != {"crits", "window_ticks", "percent"}
            or any(type(v) is not int for v in p.values())
            or not 2 <= p["crits"] <= 10 or not 10 <= p["window_ticks"] <= 400
            or not 10 <= p["percent"] <= 300):
        raise ValueError("Invalid crit_pursuit parameters")
    if type(spec["Trials"]) is not int or not 1 <= spec["Trials"] <= 20:
        raise ValueError("Trials must be 1..20")
    if type(spec["Seconds"]) is not int or not 10 <= spec["Seconds"] <= 600:
        raise ValueError("Seconds must be 10..600")
    names = set()
    for enc in spec["Encounters"]:
        if set(enc) != {"Name", "Map", "Monsters"} or not enc["Name"] or enc["Name"] in names:
            raise ValueError("Encounter names must be unique")
        names.add(enc["Name"])
        if enc["Map"] not in world["atlas"]["maps"]:
            raise ValueError(f"Unknown map {enc['Map']}")
        monsters = world["combat"][enc["Map"]]["monsters"]
        if not 1 <= len(enc["Monsters"]) <= 3:
            raise ValueError(f"{enc['Name']}: need 1..3 monsters")
        for m in enc["Monsters"]:
            if (set(m) != {"Monster", "HP", "Damage"} or m["Monster"] not in monsters
                    or any(type(m[k]) is not int or not 0 < m[k] <= 10_000_000 for k in ("HP", "Damage"))):
                raise ValueError(f"{enc['Name']}: invalid monster override {m}")


def build_worlds(spec, design_path=HERE/"reforge.json"):
    scenario = run.read(HERE/"embermoon.json")
    world, maps = run.compile_input(scenario, world=True)
    base = run.read(HERE/"legacy.json")
    end = run.read(HERE/"endgame.json")
    design = run.read(design_path)
    validate(spec, base, world)
    expansion, _ = endgame.extend(world, base, end)
    family, effect = spec["Family"], spec["Effect"]
    if family not in expansion["sets"]:
        raise ValueError(f"Family {family} has no legacy set")
    off = reforge.apply(world, scenario, design, copy.deepcopy(expansion))
    on_exp = copy.deepcopy(expansion)
    bonuses = on_exp["sets"][family]["bonuses"]
    rule = next((b for b in bonuses if b["pieces"] == effect["pieces"]), None)
    if rule is None or "effect" in rule:
        raise ValueError("Effect threshold must match an existing stat-only set bonus")
    rule["effect"] = effect["effect"]
    rule["effect_params"] = dict(effect["effect_params"])
    on = reforge.apply(world, scenario, design, on_exp)
    if on["content_version"] == off["content_version"]:
        raise ValueError("Effect toggle did not change compiled content")
    return maps, on, off


def load_samples(spec, campaign_path, hunts_path, on):
    campaign = run.read(campaign_path)
    hunts = run.read(hunts_path)
    caps = {(s["Profile"], s["Seed"], s["Family"]): next(c for c in s["Checkpoints"] if c["Threshold"] == 26)
            for s in campaign["samples"]}
    home = run.read(HERE/"players.json")["Home"]
    items = on["growth"][home]["items"]
    samples = []
    for row in hunts["rows"]:
        if row["Family"] != spec["Family"] or not row.get("Protected"):
            continue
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
        pieces = sum(1 for slot in SLOTS if items[last[slot]["item"]].get("set_id") == spec["Family"])
        if pieces < spec["Effect"]["pieces"]:
            raise ValueError(f"{key}: only {pieces} family pieces, effect would be inactive")
        samples.append(dict(Profile=row["Profile"], Family=row["Family"], Seed=row["Seed"], State=state))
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
        key = (r["Profile"], r["Seed"], r["Family"], r["Encounter"], r["Trial"])
        if key in result:
            raise ValueError(f"Duplicate fight {key}")
        result[key] = r
    return result


def band(values):
    values = [v for v in values if v is not None]
    if not values:
        return dict(n=0, mean=None, p50=None)
    return dict(n=len(values), mean=statistics.mean(values), p50=statistics.median(values))


def arm_stats(fights):
    n = len(fights)
    secs = [f["Seconds"] for f in fights]
    clear = [f for f in fights if f["End"] == "clear"]
    casts = Counter()
    for f in fights:
        casts.update(f.get("Casts") or {})
    dealt = sum(f["DPS"] * f["Seconds"] for f in fights)
    pursuit = sum(f.get("PursuitDamage", 0) for f in fights)
    return dict(
        fights=n, wins=sum(f["End"] == "clear" for f in fights),
        deaths=sum(f["End"] == "death" for f in fights), timeouts=sum(f["End"] == "timeout" for f in fights),
        win_rate=100 * len(clear) / n,
        dps=band([f["DPS"] for f in fights]), seconds=band(secs), hp=band([f["HP"] for f in clear]),
        healed=band([f["Healed"] for f in fights]), incoming=band([f["Incoming"] for f in fights]),
        pursuits=band([f.get("Pursuits", 0) for f in fights]),
        pursuit_rate=100 * sum(f.get("Pursuits", 0) > 0 for f in fights) / n,
        pursuit_damage=sum(f.get("PursuitDamage", 0) for f in fights),
        pursuit_share=100 * pursuit / dealt if dealt else None,
        crit_rate=100 * sum(f.get("Crits", 0) for f in fights) / max(1, sum(f.get("Hits", 0) for f in fights)),
        hits=band([f.get("Hits", 0) for f in fights]), crits=band([f.get("Crits", 0) for f in fights]),
        swings=band([f.get("Swings", 0) for f in fights]), moonlights=band([f.get("Moonlights", 0) for f in fights]),
        casts={k: v / n for k, v in casts.items()}, casts_per_fight=sum(casts.values()) / n,
        casts_per_second=sum(casts.values()) / sum(secs) if sum(secs) else None,
    )


def paired(on, off):
    keys = set(on) & set(off)
    if len(keys) != len(on) or len(keys) != len(off):
        raise ValueError("Unpaired mechanic fights")
    if any(on[k]["Budget"] != off[k]["Budget"] for k in keys):
        raise ValueError("Budget differs between arms")
    rows = []
    for k in sorted(keys, key=lambda x: (x[3], x[0], x[1], x[4])):
        a, b = off[k], on[k]
        rows.append(dict(encounter=k[3], profile=k[0], seed=k[1], trial=k[4],
                         off=a, on=b, dps_delta=100 * (b["DPS"] / a["DPS"] - 1) if a["DPS"] else None,
                         seconds_delta=100 * (a["Seconds"] - b["Seconds"]) / a["Seconds"] if a["Seconds"] and a["End"] == b["End"] == "clear" else None,
                         hp_delta=b["HP"] - a["HP"],
                         rescued=int(b["End"] == "clear") - int(a["End"] == "clear")))
    return rows


def summarize(pairs, profiles, order=None):
    result = {}
    for enc in order or sorted({p["encounter"] for p in pairs}):
        group = [p for p in pairs if p["encounter"] == enc]
        def block(rows):
            if not rows:
                return None
            on = arm_stats([p["on"] for p in rows])
            off = arm_stats([p["off"] for p in rows])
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
        result[enc] = dict(**block(group),
                           profiles={name: block([p for p in group if p["profile"] == name]) for name in profiles})
    return result


def fmt(x, digits=2):
    if x is None:
        return "—"
    if isinstance(x, float):
        return f"{x:.{digits}f}"
    return str(x)


def publish(out, spec, samples, pairs, summary, runs):
    labels = {sid: d.get("display_name", sid) for sid, d in run.records("skills").items()}
    report = dict(effect=spec["Effect"], family=spec["Family"], config=spec, samples=len(samples),
                  fights=len(pairs), summary=summary, raw=runs)
    encoded = json.dumps(report, ensure_ascii=False, allow_nan=False)
    (out/"report.json").write_text(encoded, encoding="utf-8")

    def table(head, body):
        return ("<div><table><thead><tr>" + "".join(f"<th>{h}</th>" for h in head)
                + "</tr></thead><tbody>" + "".join("<tr>" + "".join(f"<td>{fmt(v)}</td>" for v in r) + "</tr>" for r in body)
                + "</tbody></table></div>")

    encs = list(summary)
    html = "<h2>总览（效果关 / 开）</h2>"
    body = []
    for enc in encs:
        s = summary[enc]
        for who, key in (("关", "off"), ("开", "on")):
            a = s[key]
            body.append([enc, who, a["fights"], a["wins"], fmt(a["win_rate"], 1),
                         fmt(a["dps"]["p50"], 0), fmt(a["dps"]["mean"], 0),
                         fmt(a["seconds"]["p50"]), fmt(a["seconds"]["mean"]), fmt(a["hp"]["p50"], 1),
                         fmt(a["pursuits"]["mean"], 2), fmt(a["pursuit_rate"], 1), fmt(a["pursuit_share"], 2),
                         fmt(a["crit_rate"], 1), fmt(a["casts_per_fight"], 2)])
    html += table(["遭遇", "组别", "场数", "胜场", "胜率%", "DPS中位", "DPS均值", "时长中位s", "时长均值s",
                   "余血中位%", "追击/场", "触发率%", "追击伤害%", "暴击率%", "施法/场"], body)
    html += ('<p class="note">余血中位只统计获胜场；触发率 = 至少触发一次追击的场次占比；'
             '追击伤害% = 追击事件总伤害 / 本场总有效伤害。</p>')

    html += "<h2>配对差值（开 − 关）</h2>"
    body = []
    for enc in encs:
        s = summary[enc]
        body.append([enc, s["fights"], s["both_win"], s["both_lose"], s["rescued"], s["lost"],
                     fmt(s["hp_delta"]["mean"], 1), fmt(s["hp_delta"]["p50"], 1),
                     fmt(s["dps_gain"]["p50"], 2), fmt(s["dps_gain"]["mean"], 2),
                     fmt(s["time_saved"]["p50"], 2), fmt(s["time_saved"]["mean"], 2), fmt(s["seconds_saved"]["mean"], 2)])
    html += table(["遭遇", "配对数", "双胜", "同负", "救援", "丢失", "余血差均值", "余血差中位",
                   "DPS提升%中位", "DPS提升%均值", "节时%中位", "节时%均值", "平均节时s"], body)
    html += ('<p class="note">救援 = 关败开胜的配对；丢失 = 关胜开败；DPS提升与节时只统计双胜配对，'
             '其余指标覆盖全部配对（阵亡场余血记 0）。</p>')

    html += "<h2>分策略（效果关 → 开）</h2>"
    body = []
    for enc in encs:
        for name, b in summary[enc]["profiles"].items():
            if not b:
                continue
            body.append([enc, players.NAMES.get(name, name), b["fights"],
                         fmt(b["off"]["win_rate"], 0), fmt(b["on"]["win_rate"], 0),
                         fmt(b["off"]["dps"]["p50"], 0), fmt(b["on"]["dps"]["p50"], 0), fmt(b["dps_gain"]["p50"], 2),
                         fmt(b["off"]["seconds"]["p50"], 2), fmt(b["on"]["seconds"]["p50"], 2), fmt(b["time_saved"]["p50"], 2),
                         fmt(b["off"]["hp"]["p50"], 1), fmt(b["on"]["hp"]["p50"], 1), fmt(b["hp_delta"]["mean"], 1),
                         fmt(b["on"]["pursuits"]["mean"], 2), fmt(b["on"]["pursuit_share"], 2)])
    html += table(["遭遇", "策略", "场数", "胜率关%", "胜率开%", "DPS关中位", "DPS开中位", "DPS提升%中位",
                   "时长关中位s", "时长开中位s", "节时%中位", "余血关中位%", "余血开中位%", "余血差均值",
                   "追击/场", "追击伤害%"], body)

    html += "<h2>技能使用频率（每场平均，效果关 → 开）</h2>"
    body = []
    for enc in encs:
        s = summary[enc]
        on, off = s["on"], s["off"]
        for skill in sorted(set(on["casts"]) | set(off["casts"])):
            a, b = off["casts"].get(skill, 0), on["casts"].get(skill, 0)
            body.append([enc, labels.get(skill, skill), fmt(a, 2), fmt(b, 2), fmt(b - a, 2)])
        for label, key in (("普攻挥击", "swings"), ("月辉解放", "moonlights")):
            a, b = off[key]["mean"], on[key]["mean"]
            body.append([enc, label, fmt(a, 2), fmt(b, 2), fmt(b - a, 2)])
        a, b = off["casts_per_fight"], on["casts_per_fight"]
        body.append([enc, "合计施法", fmt(a, 2), fmt(b, 2), fmt(b - a, 2)])
    html += table(["遭遇", "技能", "关（次/场）", "开（次/场）", "差值（开−关）"], body)

    effect = spec["Effect"]
    params = effect["effect_params"]
    exclude = spec["Family"].split(".", 1)[-1]
    timeline = "、".join(
        f"{e['Name']}（" + "、".join(f"{m['Monster'].split('.')[-1]} {m['HP']} 血 / {m['Damage']} 攻" for m in e["Monsters"]) + "）"
        for e in spec["Encounters"])
    html += ("<h2>方法</h2>"
             f"<p>样本：开放兑换组的 {len(samples)} 名赤潮角色 60 小时终局真实状态（九件极境契约装 + 两件旅程装，"
             f"{exclude} 套装满 {effect['pieces']} 件生效）。两臂世界除实验效果外完全一致：同一角色、同一装备与属性预算、"
             f"同一战斗种子；每名角色每个遭遇跑 {spec['Trials']} 场（种子 = 终局种子 + 场次 × 10000019），"
             f"共 {len(samples)} × {len(spec['Encounters'])} 遭遇 × {spec['Trials']} 场 = {len(pairs)} 对。单场上限 {spec['Seconds']} 秒，消灭全部怪物即胜，角色倒下即败。</p>"
             f"<p>实验效果：<code>{effect['effect']}</code>，挂载在 {spec['Family']} 的 {effect['pieces']} 件阈值上——"
             f"{params['crits']} 次连续暴击（相邻间隔 ≤ {params['window_ticks']} tick = {params['window_ticks'] / 20:g} 秒）"
             f"触发一次追击，伤害为角色攻击的 {params['percent']}%；暴击击杀仍计入连击，触发时若原目标已倒下，"
             "追击转向角色索敌范围内最近的存活敌人。仅写入实验编译世界，正式内容未改动。</p>"
             f"<p>遭遇：{timeline}。DPS = 对怪物造成的有效伤害 / 战斗秒数；余血 = 结束时生命百分比（阵亡为 0）。"
             "追击的暴击判定消耗随机数，会使开/关两臂后续暴击序列不同步，因此小样本的胜负差含随机噪声，"
             "应结合余血差、DPS 提升与分策略分布一起看。</p>")
    template = (HERE/"mechanics.html").read_text(encoding="utf-8")
    (out/"index.html").write_text(template.replace("__REPORT__", html), encoding="utf-8")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--config", type=Path, default=HERE/"mechanics.json")
    parser.add_argument("--campaign", type=Path, default=run.ROOT/"build/balance/endgame-validation-redwake/campaign.json")
    parser.add_argument("--hunts", type=Path, default=run.ROOT/"build/balance/endgame-validation-redwake/hunts.json")
    parser.add_argument("--out", type=Path, default=run.ROOT/"build/balance/mechanics")
    parser.add_argument("--go", default="go")
    parser.add_argument("--parallel", type=int, default=9)
    args = parser.parse_args()
    if args.parallel < 1:
        parser.error("Invalid parallelism")
    spec = run.read(args.config)
    maps, on, off = build_worlds(spec)
    samples = load_samples(spec, args.campaign, args.hunts, on)
    cfg = run.read(HERE/"players.json")
    cfg.update(Maps=maps + [cfg["Home"]])
    data = dict(Players=cfg, Samples=samples, Encounters=spec["Encounters"], Trials=spec["Trials"],
                Seconds=spec["Seconds"], Prices=run.read(HERE/"builds.json")["Prices"])
    off_raw = run_arm(off, data, args.go, args.parallel)
    on_raw = run_arm(on, data, args.go, args.parallel)
    off_idx, on_idx = index(off_raw), index(on_raw)
    pairs = paired(on_idx, off_idx)
    profiles = [p["Name"] for p in cfg["Profiles"]]
    summary = summarize(pairs, profiles, [e["Name"] for e in spec["Encounters"]])
    args.out.mkdir(parents=True, exist_ok=True)
    runs = dict(off=off_raw, on=on_raw)
    publish(args.out, spec, samples, pairs, summary, runs)
    print(len(samples), "角色", len(pairs), "对战斗", args.out/"index.html")


if __name__ == "__main__":
    main()
