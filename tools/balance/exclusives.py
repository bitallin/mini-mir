"""Paired nine-piece set vs boss-exclusive mixed loadouts on saved endgame states."""
import argparse
import copy
import json
import re
from pathlib import Path

import mechanics
import players
import run

HERE = players.HERE
SLOT_KEYS = {"weapon": "weapon", "medal": "medal", "necklace": "necklace", "ring": "ring_1",
             "bracelet": "bracelet_1", "armor": "armor", "helmet": "helmet", "belt": "belt", "boots": "boots"}
SECOND_SLOT = {"ring": "ring_2", "bracelet": "bracelet_2"}
SLOT_NAMES = {"weapon": "武器", "medal": "徽章", "necklace": "项链", "ring": "戒指", "bracelet": "护腕",
              "armor": "重铠", "helmet": "面甲", "belt": "束带", "boots": "战靴"}
PLACEMENT_NAMES = {"replace": "替换套装位（8 件套）", "second": "第二槽（保留 9 件套）"}


def effect_library():
    result = {}
    for item in run.records("items").values():
        effect = item.get("unique_effect")
        if effect:
            result[effect["id"]] = effect
    return result


def validate(spec, legacy, world):
    if set(spec) != {"Trials", "Seconds", "Families", "Encounters", "Relics"}:
        raise ValueError("Unexpected exclusives config keys")
    if type(spec["Trials"]) is not int or not 1 <= spec["Trials"] <= 20:
        raise ValueError("Trials must be 1..20")
    if type(spec["Seconds"]) is not int or not 10 <= spec["Seconds"] <= 600:
        raise ValueError("Seconds must be 10..600")
    families = {"set." + f["id"] for f in legacy["Families"]}
    chosen = spec["Families"]
    if (not isinstance(chosen, list) or not chosen or len(set(chosen)) != len(chosen)
            or any(f not in families for f in chosen)):
        raise ValueError("Unknown or duplicate family")
    mechanics.validate_encounters(spec["Encounters"], world)
    relics = spec["Relics"]
    if not isinstance(relics, list) or not 1 <= len(relics) <= 8:
        raise ValueError("Relics must be a non-empty list")
    affixes = run.records("affixes")
    monsters = set(run.records("monsters"))
    effects = effect_library()
    keys = set()
    for relic in relics:
        if (not isinstance(relic, dict)
                or set(relic) != {"Key", "Name", "Boss", "Slot", "Asset", "Base", "Affixes", "Effect"}
                or not isinstance(relic["Key"], str) or not re.fullmatch(r"[a-z][a-z0-9_]*", relic["Key"])
                or relic["Key"] in keys or not isinstance(relic["Name"], str) or not relic["Name"]):
            raise ValueError(f"Invalid relic {relic}")
        keys.add(relic["Key"])
        if relic["Boss"] not in monsters:
            raise ValueError(f"Unknown boss {relic['Boss']}")
        if relic["Slot"] not in SLOT_KEYS:
            raise ValueError(f"Unsupported relic slot {relic['Slot']}")
        if not isinstance(relic["Asset"], str) or not re.fullmatch(r"asset\.[a-z][a-z0-9_]{0,63}", relic["Asset"]):
            raise ValueError(f"{relic['Key']}: invalid asset")
        base = relic["Base"]
        if (not isinstance(base, list) or len(base) != 3 or any(type(v) is not int for v in base)
                or not 0 <= base[0] <= 200 or not 0 <= base[1] <= 200 or not 0 <= base[2] <= 500):
            raise ValueError(f"{relic['Key']}: invalid base stats")
        fixed = relic["Affixes"]
        if not isinstance(fixed, list) or not 1 <= len(fixed) <= 3 or len(set(fixed)) != len(fixed):
            raise ValueError(f"{relic['Key']}: need 1..3 distinct fixed affixes")
        stats = set()
        for affix_id in fixed:
            rule = affixes.get(affix_id)
            if (rule is None or rule.get("min_tier", 1) > 10 or relic["Slot"] not in rule["slots"]
                    or rule["stat"] in stats):
                raise ValueError(f"{relic['Key']}: invalid fixed affix {affix_id}")
            stats.add(rule["stat"])
        if relic["Effect"] not in effects:
            raise ValueError(f"{relic['Key']}: unknown unique effect {relic['Effect']}")


def relic_items(spec):
    effects = effect_library()
    items = {}
    for relic in spec["Relics"]:
        item_id = "item.exclusive_" + relic["Key"]
        items[item_id] = dict(
            schema_version=1, id=item_id, display_name=relic["Name"], kind="equipment", asset=relic["Asset"],
            slot=relic["Slot"], rarity="epic", attack_bonus=relic["Base"][0], defense_bonus=relic["Base"][1],
            max_hp_bonus=relic["Base"][2], tier=10, level_req=26, starter=False,
            fixed_affixes=list(relic["Affixes"]), unique_effect=dict(effects[relic["Effect"]]))
    return items


def affix_value(rule, curves, tier=10):
    growth = rule.get("growth", "")
    curve = curves.get(growth) if growth else None
    multiplier = curve[min(tier, len(curve)) - 1] if curve else 100
    return max(1, (rule["max"] * multiplier + 50) // 100)


def owned_relics(spec, world):
    home = run.read(HERE / "players.json")["Home"]
    growth = world["growth"][home]
    affixes, curves = growth["affixes"], growth["affix_growth"]
    result = {}
    for relic in spec["Relics"]:
        result[relic["Key"]] = dict(
            item="item.exclusive_" + relic["Key"],
            affixes=[dict(id=aid, stat=affixes[aid]["stat"], value=affix_value(affixes[aid], curves))
                     for aid in relic["Affixes"]])
    return result


def variants(spec):
    result = []
    for relic in spec["Relics"]:
        result.append(dict(key=relic["Key"] + ":replace", label=relic["Key"] + ":replace", relic=relic,
                           placement="replace", category=relic["Slot"], slot=SLOT_KEYS[relic["Slot"]], pieces=8))
        if relic["Slot"] in SECOND_SLOT:
            result.append(dict(key=relic["Key"] + ":second", label=relic["Key"] + ":second", relic=relic,
                               placement="second", category=relic["Slot"], slot=SECOND_SLOT[relic["Slot"]], pieces=9))
    return result


def apply_variant(state, slot_key, owned):
    result = copy.deepcopy(state)
    old = result["equipment"].get(slot_key)
    ids = {item["id"] for item in result["bag"]}
    if old not in ids:
        raise ValueError(f"Missing equipped instance {slot_key}:{old}")
    if owned["id"] in ids:
        raise ValueError(f"Instance id collision {owned['id']}")
    result["bag"] = [item for item in result["bag"] if item["id"] != old]
    result["bag"].append(owned)
    result["equipment"][slot_key] = owned["id"]
    if slot_key == "weapon":
        result["equipped"] = owned["id"]
    if len(result["bag"]) > result["bag_capacity"]:
        raise ValueError("Reconstructed bag over capacity")
    return result


def build_samples(spec, world, sources):
    caps, rows = sources
    home = run.read(HERE / "players.json")["Home"]
    items = world["growth"][home]["items"]
    relics = owned_relics(spec, world)
    specs = variants(spec)
    samples = []
    for family in spec["Families"]:
        for row in rows:
            if row["Family"] != family:
                continue
            base_state, _ = mechanics.reconstruct_state(caps, row)
            samples.append(dict(Profile=row["Profile"], Family=family, Label="base", Seed=row["Seed"], State=base_state))
            for variant in specs:
                key = variant["relic"]["Key"]
                inst = dict(id=f"mix.{key}.{variant['placement']}", item=relics[key]["item"],
                            affixes=[dict(a) for a in relics[key]["affixes"]])
                state = apply_variant(base_state, variant["slot"], inst)
                bag = {item["id"]: item for item in state["bag"]}
                pieces = sum(1 for slot in mechanics.SLOTS
                             if items[bag[state["equipment"][slot]]["item"]].get("set_id") == family)
                if pieces != variant["pieces"]:
                    raise ValueError(f"{row['Profile']}/{row['Seed']} {variant['label']}: {pieces} set pieces")
                samples.append(dict(Profile=row["Profile"], Family=family, Label=variant["label"],
                                    Seed=row["Seed"], State=state))
    if not samples:
        raise ValueError("No protected samples for the chosen families")
    return samples


def analyze(spec, raw):
    idx = {}
    for row in raw:
        key = (row["Profile"], row["Seed"], row["Family"], row["Encounter"], row["Trial"], row.get("Label", ""))
        if key in idx:
            raise ValueError(f"Duplicate fight {key}")
        idx[key] = row
    profiles = [p["Name"] for p in run.read(HERE / "players.json")["Profiles"]]
    encounters = [e["Name"] for e in spec["Encounters"]]
    results = []
    for family in spec["Families"]:
        for variant in variants(spec):
            rows = []
            for enc in encounters:
                keys = sorted({(k[0], k[1], k[4]) for k in idx
                               if k[2] == family and k[3] == enc and k[5] == "base"})
                for profile, seed, trial in keys:
                    on = idx.get((profile, seed, family, enc, trial, variant["label"]))
                    off = idx.get((profile, seed, family, enc, trial, "base"))
                    if on is None or off is None:
                        raise ValueError(f"Unpaired fight {family} {variant['label']} {profile}/{seed}/{enc}/{trial}")
                    rows.append(dict(encounter=enc, profile=profile, seed=seed, trial=trial,
                                     off=off, on=on, hp_delta=on["HP"] - off["HP"],
                                     rescued=int(on["End"] == "clear") - int(off["End"] == "clear")))
            results.append(dict(
                family=family, variant=variant, fights=len(rows),
                overall=mechanics.block_stats(rows, None),
                encounters={enc: mechanics.block_stats([r for r in rows if r["encounter"] == enc], None)
                            for enc in encounters},
                profiles={name: mechanics.block_stats([r for r in rows if r["profile"] == name], None)
                          for name in profiles}))
    return results


def fmt(x, digits=2):
    return mechanics.fmt(x, digits)


def publish(out, spec, results, raw_count, world):
    legacy = run.read(HERE / "legacy.json")
    families = {"set." + f["id"]: f["name"] for f in legacy["Families"]}
    monsters = {mid: m.get("display_name", mid) for mid, m in run.records("monsters").items()}
    effects = effect_library()
    report = dict(config=spec, results=[
        dict(family=r["family"], variant=r["variant"]["label"], placement=r["variant"]["placement"],
             slot=r["variant"]["slot"], overall=r["overall"], encounters=r["encounters"], profiles=r["profiles"])
        for r in results], raw_fights=raw_count)
    owned = owned_relics(spec, world)
    report["relics"] = []
    for relic in spec["Relics"]:
        report["relics"].append(dict(key=relic["Key"], name=relic["Name"], boss=relic["Boss"], slot=relic["Slot"],
                                     base=relic["Base"], effect=relic["Effect"], affixes=owned[relic["Key"]]["affixes"]))
    (out / "report.json").write_text(json.dumps(report, ensure_ascii=False, allow_nan=False), encoding="utf-8")

    body = []
    for relic, owned_def in zip(spec["Relics"], report["relics"]):
        affix_text = "，".join(f"{owned_def['affixes'][i]['id'].split('.')[-1]} +{owned_def['affixes'][i]['value']}"
                              f"（{owned_def['affixes'][i]['stat']}）" for i in range(len(owned_def["affixes"])))
        effect = effects[relic["Effect"]]
        body.append([relic["Name"], relic["Key"], monsters.get(relic["Boss"], relic["Boss"]), SLOT_NAMES[relic["Slot"]],
                     f'{relic["Base"][0]} / {relic["Base"][1]} / {relic["Base"][2]}', affix_text,
                     f'{effect["display_name"]}（{effect["id"]}）：{effect["description"]}'])
    html = "<h2>首领专属候选（实验装备，tier 10 · 26 级 · 史诗传世）</h2>"
    html += mechanics.table(["名称", "Key", "首领", "槽位", "基础 攻/防/血", "固定词缀（tier 10 满值）", "传世效果"], body)

    html += "<h2>混搭总览（三遭遇合计，九件套 → 方案）</h2>"
    body = []
    for r in results:
        v, s = r["variant"], r["overall"]
        on, off = s["on"], s["off"]
        name = v["relic"]["Name"]
        body.append([families.get(r["family"], r["family"]), name,
                     PLACEMENT_NAMES[v["placement"]] + f' · {SLOT_NAMES[v["category"]]}', v["pieces"], s["fights"],
                     f'{off["wins"]} → {on["wins"]} / {s["fights"]}', f'{s["rescued"]} / {s["lost"]}',
                     fmt(s["hp_delta"]["mean"], 1),
                     f'{fmt(s["dps_gain"]["p50"], 2)} / {fmt(s["dps_gain"]["mean"], 2)}',
                     f'{fmt(s["time_saved"]["p50"], 2)} / {fmt(s["time_saved"]["mean"], 2)}',
                     fmt(s["seconds_saved"]["mean"], 2)])
    html += mechanics.table(["流派", "专属", "放置 · 槽位", "套装件数", "场数", "胜场 关→开", "救援/丢失", "余血差均值",
                             "双胜DPS提升% 中位/均值", "双胜节时% 中位/均值", "平均节时s"], body)
    html += ('<p class="note">关 = 角色自己的九件套终局配装；开 = 只把目标槽位换成该专属（其余装备、词缀、预算不变）。'
             "替换套装位：8 件家族装 + 1 件专属，仍保留 8 件套机制；第二槽：戒指/护腕专属放进副戒/副腕槽，"
             "保留全部 9 件家族装。救援 = 关败开胜，丢失 = 关胜开败；双胜 DPS 提升与节时只统计双方均胜的配对。</p>")

    html += "<h2>分遭遇（九件套 → 方案）</h2>"
    body = []
    for r in results:
        v = r["variant"]
        for enc, s in r["encounters"].items():
            on, off = s["on"], s["off"]
            body.append([families.get(r["family"], r["family"]), v["relic"]["Name"], PLACEMENT_NAMES[v["placement"]],
                         enc, f'{off["wins"]} → {on["wins"]} / {s["fights"]}', f'{s["rescued"]} / {s["lost"]}',
                         fmt(s["hp_delta"]["mean"], 1), fmt(s["dps_gain"]["p50"], 2), fmt(s["dps_gain"]["mean"], 2),
                         fmt(s["time_saved"]["p50"], 2), fmt(s["time_saved"]["mean"], 2),
                         f'{fmt(off["hp"]["p50"], 1)} → {fmt(on["hp"]["p50"], 1)}'])
    html += mechanics.table(["流派", "专属", "放置", "遭遇", "胜场 关→开", "救援/丢失", "余血差均值", "DPS提升%中位",
                             "DPS提升%均值", "节时%中位", "节时%均值", "胜场余血中位% 关→开"], body)

    html += "<h2>分策略（三遭遇合计，九件套 → 方案）</h2>"
    body = []
    for r in results:
        v = r["variant"]
        for profile, s in r["profiles"].items():
            if not s:
                continue
            on, off = s["on"], s["off"]
            body.append([families.get(r["family"], r["family"]), v["relic"]["Name"], PLACEMENT_NAMES[v["placement"]],
                         players.NAMES.get(profile, profile), s["fights"], f'{off["wins"]} → {on["wins"]}',
                         fmt(s["hp_delta"]["mean"], 1), fmt(s["dps_gain"]["mean"], 2), fmt(s["time_saved"]["mean"], 2)])
    html += mechanics.table(["流派", "专属", "放置", "策略", "场数", "胜场 关→开", "余血差均值", "DPS提升%均值", "节时%均值"], body)

    timeline = "、".join(
        f"{e['Name']}（" + "、".join(f"{m['Monster'].split('.')[-1]} {m['HP']} 血 / {m['Damage']} 攻" for m in e["Monsters"]) + "）"
        for e in spec["Encounters"])
    html += ("<h2>方法</h2>"
             f"<p>样本：开放兑换组 {len(spec['Families'])} 个流派共 36 名角色的 60 小时终局真实状态，基准为各角色自己的九件套终局配装；"
             "实验世界沿用 mechanics.json 启用的三流派候选机制（8 件阈值均成立，替换套装位后仍为 8 件）。"
             "专属为实验新增的传世装备：tier 10、26 级、史诗、不含套装 ID，固定词缀按 tier 10 满值确定性生成。"
             f"每个方案每个遭遇每名角色 {spec['Trials']} 场（种子 = 终局种子 + 场次 × 10000019），"
             f"合计 {raw_count} 场战斗。单场上限 {spec['Seconds']} 秒。遭遇：{timeline}。</p>"
             "<p>DPS = 对怪物造成的有效伤害 / 战斗秒数；余血 = 结束时生命百分比（阵亡为 0）；余血差 = 方案 − 九件套（阵亡场记 0，"
             "覆盖全部配对）；双胜 DPS 提升与节时只在双方均胜的配对中计算。固定词缀在装备时自动满值，"
             "相同属性不会重复；超出的词缀收益会直接反映在 DPS 上，可能让专属成为唯一最优（本实验要回答的问题）。</p>"
             "<p>限制：只评估隔离场地内的战斗数值，没有模拟专属掉落归属、刷取成本、虚拟玩家是否换图或是否愿意打破九件套；"
             "专属基础数值为第一版人工候选；第二槽方案没有计入副戒/副腕旅程装的其余收益（如移速、抗性），"
             "且实战中若专属可放第二槽会直接叠加在九件套之上。</p>")
    template = (HERE / "exclusives.html").read_text(encoding="utf-8")
    (out / "index.html").write_text(template.replace("__REPORT__", html), encoding="utf-8")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--config", type=Path, default=HERE / "exclusives.json")
    parser.add_argument("--campaign", type=Path, default=run.ROOT / "build/balance/endgame-validation-redwake/campaign.json")
    parser.add_argument("--hunts", type=Path, default=run.ROOT / "build/balance/endgame-validation-redwake/hunts.json")
    parser.add_argument("--out", type=Path, default=run.ROOT / "build/balance/exclusives")
    parser.add_argument("--go", default="go")
    parser.add_argument("--parallel", type=int, default=9)
    args = parser.parse_args()
    if args.parallel < 1:
        parser.error("Invalid parallelism")
    spec = run.read(args.config)
    ctx = mechanics.load_base()
    validate(spec, ctx["base"], ctx["world"])
    experiments = run.read(HERE / "mechanics.json")["Experiments"]
    world = mechanics.build_combined_world(ctx, experiments, relic_items(spec))
    sources = mechanics.load_sources(args.campaign, args.hunts)
    samples = build_samples(spec, world, sources)
    cfg = run.read(HERE / "players.json")
    world_cfg = dict(cfg, Maps=ctx["maps"] + [cfg["Home"]])
    data = dict(Players=world_cfg, Samples=samples, Encounters=spec["Encounters"], Trials=spec["Trials"],
                Seconds=spec["Seconds"], Prices=run.read(HERE / "builds.json")["Prices"])
    raw = mechanics.run_arm(world, data, args.go, args.parallel)
    results = analyze(spec, raw)
    args.out.mkdir(parents=True, exist_ok=True)
    (args.out / "raw.json").write_text(json.dumps(raw, ensure_ascii=False, allow_nan=False), encoding="utf-8")
    publish(args.out, spec, results, len(raw), world)
    print(len(samples), "样本", len(results), "个对照", args.out / "index.html")


if __name__ == "__main__":
    main()
