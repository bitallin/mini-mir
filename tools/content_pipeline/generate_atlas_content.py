#!/usr/bin/env python3
"""Deterministically derive the world atlas and travel source content.

Reads the authored map/portal sources and writes content/atlas/atlas.json with
world/continent placement, per-map hierarchy metadata, named regions, waypoint
locations and configurable travel rules. Stable IDs come from the existing map
and portal IDs so new maps only need an entry in MAP_HINTS below.
"""

import argparse
import json
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))

import build_maps

ATLAS_PATH = Path("content/atlas/atlas.json")
MAP_SOURCE = Path("content/maps")
PORTAL_SOURCE = Path("content/portals")

WORLD = {
    "id": "world.moonfall",
    "display_name": "月陨之境",
    "summary": "蚀月坠落之后碎裂的三块大陆。余烬与霜风隔海相望，沉星海仍被雾锁。",
    "art": "world_map.png",
    "continents": [
        {
            "id": "continent.embermoon",
            "display_name": "烬月大陆",
            "summary": "余烬月城、灰烬边关与五座危险秘境。",
            "accent": "#c89653",
            "rect": [0.04, 0.28, 0.50, 0.54],
            "art": "continent_embermoon.png",
            "order": 1,
            "status": "open",
        },
        {
            "id": "continent.frostfall",
            "display_name": "霜陨北境",
            "summary": "海雾尽头的霜封群岛，凛风哨站扼守界门。",
            "accent": "#8fb6cc",
            "rect": [0.58, 0.06, 0.38, 0.40],
            "art": "continent_frostfall.png",
            "order": 2,
            "status": "open",
        },
        {
            "id": "continent.drowned",
            "display_name": "沉星海",
            "summary": "尚未开启的远洋群岛，潮声里藏着旧神的名讳。",
            "accent": "#6a8a9a",
            "rect": [0.56, 0.54, 0.40, 0.40],
            "art": "continent_drowned.png",
            "order": 3,
            "status": "locked",
        },
    ],
    "links": [
        {"from": "continent.embermoon", "to": "continent.frostfall", "label": "界门航路"},
        {"from": "continent.embermoon", "to": "continent.drowned", "label": "沉星航路（未启）"},
    ],
}

CONTINENT_BY_MAP = {
    "map.frostfall_outpost": "continent.frostfall",
}

# Rect placements (normalized on the continent art), summaries and level bands.
MAP_HINTS = {
    "map.embermoon_city": {"rect": [0.64, 0.36, 0.20, 0.20], "category": "city", "levels": [1, 1],
                            "summary": "烬月大陆最后的月泉城邦，安全区与传送阵枢纽。"},
    "map.embermoon_wilds": {"rect": [0.32, 0.34, 0.28, 0.28], "category": "wild", "levels": [1, 16],
                             "summary": "灰烬旷野与五尊游荡领主，通往五座秘境的岔路。", "safe_name": "边关营地"},
    "map.bonecrypt_1": {"rect": [0.06, 0.08, 0.20, 0.20], "category": "dungeon", "levels": [3, 5],
                         "summary": "守夜军陵一层，亡者骨甲在回廊里列队。"},
    "map.bonecrypt_2": {"rect": [0.06, 0.08, 0.20, 0.20], "category": "dungeon", "levels": [4, 5],
                         "summary": "守夜军陵二层，亡者军营的石棺间仍飘着旧军旗。"},
    "map.bonecrypt_3": {"rect": [0.06, 0.08, 0.20, 0.20], "category": "dungeon", "levels": [4, 5],
                         "summary": "守夜军陵三层，六座校场拱卫着通向寝陵的长道。"},
    "map.bonecrypt_4": {"rect": [0.06, 0.08, 0.20, 0.20], "category": "dungeon", "levels": [4, 5],
                         "summary": "守夜军陵深处的主教寝陵，蚀骸主教镇守于此。"},
    "map.drowned_mire_1": {"rect": [0.06, 0.40, 0.22, 0.22], "category": "dungeon", "levels": [6, 8],
                            "summary": "蚀骨深渊一层，碎骨环谷的裂坑间栈道回环。"},
    "map.drowned_mire_2": {"rect": [0.06, 0.40, 0.22, 0.22], "category": "dungeon", "levels": [7, 8],
                            "summary": "蚀骨深渊二层，断桥与石梁横跨两岸深壑。"},
    "map.drowned_mire_3": {"rect": [0.06, 0.40, 0.22, 0.22], "category": "dungeon", "levels": [8, 9],
                            "summary": "蚀骨深渊三层，四座石台以环桥悬于中央裂渊。"},
    "map.drowned_mire_4": {"rect": [0.06, 0.40, 0.22, 0.22], "category": "dungeon", "levels": [9, 9],
                            "summary": "蚀骨深渊底层的巨骸圣所，巨骨拱卫着祭坛。"},
    "map.cinder_forge_1": {"rect": [0.36, 0.08, 0.22, 0.20], "category": "dungeon", "levels": [10, 11],
                            "summary": "熔脊深坑一层，矿轨环坑绕行井架与炉塔，轨枕浸在熔光里。"},
    "map.cinder_forge_2": {"rect": [0.36, 0.08, 0.22, 0.20], "category": "dungeon", "levels": [11, 12],
                            "summary": "熔脊深坑二层，十二座铸台悬于熔渠之上，吊锅与炉门吞吐热浪。"},
    "map.cinder_forge_3": {"rect": [0.36, 0.08, 0.22, 0.20], "category": "dungeon", "levels": [12, 13],
                            "summary": "熔脊深坑三层，六座锻台以辐桥汇向轮心熔炉，外环串联熔流。"},
    "map.cinder_forge_4": {"rect": [0.36, 0.08, 0.22, 0.20], "category": "dungeon", "levels": [13, 13],
                            "summary": "熔脊深坑深处的暴君熔炉，巨砧与悬锤镇守熔脊徽台。"},
    "map.frostcrow_keep_1": {"rect": [0.64, 0.68, 0.22, 0.22], "category": "dungeon", "levels": [13, 14],
                              "summary": "绕过雪岭哨楼，沿弯道抵达东侧月门。"},
    "map.frostcrow_keep_2": {"rect": [0.64, 0.68, 0.22, 0.22], "category": "dungeon", "levels": [14, 15],
                              "summary": "南北两座箭楼守望双庭，中央城道直通东门。"},
    "map.frostcrow_keep_3": {"rect": [0.64, 0.68, 0.22, 0.22], "category": "dungeon", "levels": [15, 16],
                              "summary": "巡守镜湖环道，穿过冰心石桥截击百夫长。"},
    "map.frostcrow_keep_4": {"rect": [0.64, 0.68, 0.22, 0.22], "category": "dungeon", "levels": [16, 16],
                              "summary": "沿双翼回廊登上王座，迎战伊瑟琳·霜鸦公爵。"},
    "map.abyssal_moonwell_1": {"rect": [0.06, 0.72, 0.22, 0.22], "category": "dungeon", "levels": [16, 17],
                                "summary": "月蚀圣陵一层，星盘前庭与辉月祭台矗立在幽暗虚空之上。"},
    "map.abyssal_moonwell_2": {"rect": [0.06, 0.72, 0.22, 0.22], "category": "dungeon", "levels": [17, 18],
                                "summary": "月蚀圣陵二层，双环月廊环抱新月祭台与日晷天井。"},
    "map.abyssal_moonwell_3": {"rect": [0.06, 0.72, 0.22, 0.22], "category": "dungeon", "levels": [18, 19],
                                "summary": "月蚀圣陵三层，五曜星台以弧桥织成星河罗网。"},
    "map.abyssal_moonwell_4": {"rect": [0.06, 0.72, 0.22, 0.22], "category": "dungeon", "levels": [19, 19],
                                "summary": "月蚀圣陵深处的日蚀圣殿，月相轮盘与日蚀王座俯瞰虚空。"},
    "map.crown_sanctum": {"rect": [0.40, 0.80, 0.16, 0.16], "category": "dungeon", "levels": [2, 6],
                           "summary": "旧边境的烬冠圣所，烬冠领主守着余火回廊。"},
    "map.nightfall_ashroad": {"rect": [0.36, 0.62, 0.16, 0.14], "category": "wild", "levels": [1, 4],
                               "summary": "旧边境的灰烬古道，营火、断门与烬冠祭坛。"},
    "map.frostfall_outpost": {"rect": [0.18, 0.28, 0.42, 0.44], "category": "outpost", "levels": [5, 12],
                               "summary": "霜陨北境的界门哨站，跨大陆航路的落脚点。", "safe_name": "哨站营地"},
    "map.phase0_fixture": {"rect": [0.02, 0.02, 0.08, 0.08], "category": "test", "levels": [1, 1],
                            "hidden": True, "summary": "Phase 0 导入测试图。"},
}

SAFE_REGION_NAMES = {"city": "月泉广场", "outpost": "哨站营地", "wild": "边关营地", "dungeon": "入口营地"}

# Waypoints: stable ID, map, preferred location, unlock condition and display copy.
WAYPOINTS = [
    {"id": "waypoint.embermoon_city", "map": "map.embermoon_city", "position_xz": [-10.5, 10],
     "display_name": "月泉传送阵", "summary": "余烬月城的古月脉传送阵，已与旅者结契。",
     "unlock": {"initial": True, "visit": True, "level": 1}},
    {"id": "waypoint.embermoon_wilds", "map": "map.embermoon_wilds", "position_xz": [-52, 5],
     "display_name": "边关传送阵", "summary": "踏入边关营地后点亮，可直返各层入口阵。",
     "unlock": {"initial": False, "visit": True, "level": 1}},
    {"id": "waypoint.bonecrypt", "map": "map.bonecrypt_1", "position_xz": None,
     "display_name": "军陵入口阵", "summary": "首次踏入守夜军陵入口营地后点亮。",
     "unlock": {"initial": False, "visit": True, "level": 3}},
    {"id": "waypoint.drowned_mire", "map": "map.drowned_mire_1", "position_xz": None,
     "display_name": "深渊入口阵", "summary": "首次踏入蚀骨深渊入口营地后点亮。",
     "unlock": {"initial": False, "visit": True, "level": 6}},
    {"id": "waypoint.cinder_forge", "map": "map.cinder_forge_1", "position_xz": None,
     "display_name": "深坑入口阵", "summary": "首次踏入熔脊深坑（矿轨环坑）入口营地后点亮。",
     "unlock": {"initial": False, "visit": True, "level": 10}},
    {"id": "waypoint.frostcrow_keep", "map": "map.frostcrow_keep_1", "position_xz": None,
     "display_name": "冰堡入口阵", "summary": "首次踏入霜鸦冰堡入口营地后点亮。",
     "unlock": {"initial": False, "visit": True, "level": 13}},
    {"id": "waypoint.abyssal_moonwell", "map": "map.abyssal_moonwell_1", "position_xz": None,
     "display_name": "圣陵入口阵", "summary": "首次踏入月蚀圣陵入口营地后点亮。",
     "unlock": {"initial": False, "visit": True, "level": 16}},
    {"id": "waypoint.frostfall_outpost", "map": "map.frostfall_outpost", "position_xz": [-10, 4],
     "display_name": "凛风界阵", "summary": "达到 5 级后自动结契，可从任意点亮传送阵跨大陆抵达。",
     "unlock": {"initial": False, "visit": False, "level": 5}},
]

TRAVEL = {
    "combat_lock_ticks": 100,
    "modes": {
        "waypoint": {
            "display_name": "定点传送", "summary": "传送到已点亮的地图传送阵；跨大陆需额外金币。",
            "icon": "travel_waypoint", "gold": 20, "cross_continent_gold": 45, "item": "", "item_count": 0,
            "cooldown_ticks": 200, "forbid_in_no_teleport": True,
        },
        "town": {
            "display_name": "回城", "summary": "返回最近驻留的城镇；持有回城卷轴时优先消耗卷轴。",
            "icon": "travel_town", "gold": 25, "item": "item.return_scroll", "item_count": 1,
            "cooldown_ticks": 600, "forbid_in_no_teleport": True,
        },
        "random": {
            "display_name": "随机传送", "summary": "在野外随机安全落点现身；持有随机传送卷轴时优先消耗卷轴。",
            "icon": "travel_random", "gold": 20, "item": "item.random_scroll", "item_count": 1,
            "cooldown_ticks": 600, "forbid_in_no_teleport": True,
            "allow_categories": ["wild"], "forbid_safe_zone": True, "min_distance_m": 18,
        },
    },
}

SKIPPED_LANDMARK_KINDS = {"signpost", "banner", "hearth", "anvil", "bone_pile", "tent"}
FORBID_ARENA = ["town", "random", "waypoint"]


def circle_polygon(cx, cz, radius, bounds, points=10):
    half_x, half_z = bounds[0] * 0.5, bounds[1] * 0.5
    radius = min(radius, half_x - abs(cx) - 0.5, half_z - abs(cz) - 0.5)
    if radius < 1.5:
        return None
    return [[round(cx + radius * math.cos(math.tau * index / points), 2),
             round(cz + radius * math.sin(math.tau * index / points), 2)] for index in range(points)]


def slug_of(map_id):
    return map_id.split(".", 1)[1]


def map_hierarchy(map_id, record):
    slug = slug_of(map_id)
    layout = record.get("layout", {})
    kind = layout.get("kind", "legacy")
    hint = MAP_HINTS.get(map_id)
    if hint is None:
        # New maps only need a hint entry for placement; fall back to safe metadata.
        hint = {"rect": [0.4, 0.4, 0.14, 0.14], "category": "dungeon" if kind == "dungeon" else "wild",
                "levels": [1, 10], "summary": record.get("display_name", map_id)}
    category = hint["category"]
    parts = slug.rsplit("_", 1)
    if kind == "dungeon" and len(parts) == 2 and parts[1].isdigit():
        group, layer = parts[0], int(parts[1])
        layers = sum(1 for path in sorted((ROOT / MAP_SOURCE).glob(f"{group}_*.json")))
    else:
        group, layer, layers = slug, 1, 1
    short_name = record["display_name"].split("·")[0].strip()
    regions = build_regions(map_id, slug, layout, record["bounds_m"], category, hint, short_name)
    entry = {
        "continent": CONTINENT_BY_MAP.get(map_id, "continent.embermoon"),
        "category": category,
        "group": group,
        "layer": layer,
        "layers": max(layers, layer),
        "short_name": short_name,
        "summary": hint["summary"],
        "recommended_level": hint["levels"],
        "rect": hint["rect"],
        "regions": regions,
    }
    if hint.get("hidden"):
        entry["hidden"] = True
    return entry


def build_regions(map_id, slug, layout, bounds, category, hint, short_name):
    regions = []
    arena = layout.get("boss_arena")
    if arena is not None:
        ax, az = arena["center_xz"]
        hx, hz = arena["size_m"][0] * 0.5, arena["size_m"][1] * 0.5
        regions.append({
            "id": f"region.{slug}_lord", "display_name": f"{short_name} · 领主场地",
            "polygon_xz": [[ax - hx, az - hz], [ax + hx, az - hz], [ax + hx, az + hz], [ax - hx, az + hz]],
            "forbid": list(FORBID_ARENA),
        })
    safe = layout.get("safe_zone")
    if safe is not None:
        name = hint.get("safe_name") or SAFE_REGION_NAMES.get(category, "安全区")
        if map_id == "map.embermoon_city":
            name = "月泉广场"
        regions.append({"id": f"region.{slug}_safe", "display_name": name, "polygon_xz": safe["polygon_xz"]})
    for landmark in layout.get("landmarks", []):
        if len(regions) >= 12:
            break
        if landmark["kind"] in SKIPPED_LANDMARK_KINDS:
            continue
        polygon = circle_polygon(landmark["position_xz"][0], landmark["position_xz"][1],
                                 max(landmark["radius_m"] + 4.0, 6.0), bounds)
        if polygon is None:
            continue
        suffix = landmark["id"].split(".", 1)[1]
        regions.append({"id": f"region.{slug}_{suffix}", "display_name": landmark["display_name"],
                        "polygon_xz": polygon})
    if not regions:
        regions.append({"id": f"region.{slug}_field", "display_name": short_name,
                        "polygon_xz": [[-bounds[0] * 0.5, -bounds[1] * 0.5], [bounds[0] * 0.5, -bounds[1] * 0.5],
                                       [bounds[0] * 0.5, bounds[1] * 0.5], [-bounds[0] * 0.5, bounds[1] * 0.5]]})
    return regions


def waypoint_valid(record, portals, x, z, avoid):
    layout = record["layout"]
    radius = layout.get("character_radius_m", 0.4)
    if not build_maps.in_bounds(record, x, z, -0.5):
        return False
    if not build_maps.point_in_polygon(x, z, layout["safe_zone"]["polygon_xz"]):
        return False
    if not build_maps.walkable_contains(layout, x, z, 0.05):
        return False
    for blocker in layout["blockers"]:
        if build_maps.blocker_distance(x, z, blocker) <= radius + 0.5:
            return False
    for other in avoid:
        if math.hypot(x - other[0], z - other[1]) < 2.0:
            return False
    for portal in portals:
        if math.hypot(x - portal["position_xz"][0], z - portal["position_xz"][1]) < portal["radius_m"] + 1.5:
            return False
    return True


def choose_waypoint_position(record, portals, preferred):
    layout = record["layout"]
    spawn = record["spawn_xz_m"]
    avoid = [spawn] + [portal["position_xz"] for portal in portals]
    candidates = []
    if preferred is not None:
        candidates.append(tuple(preferred))
    for distance in (3.5, 4.5, 5.5, 6.5):
        for step in range(16):
            angle = math.tau * step / 16
            candidates.append((round(spawn[0] + math.cos(angle) * distance, 2),
                               round(spawn[1] + math.sin(angle) * distance, 2)))
    for x, z in candidates:
        if waypoint_valid(record, portals, x, z, avoid):
            return [x, z]
    raise ValueError(f"no valid waypoint position for {record['id']}")


def build_atlas(repo_root=ROOT):
    repo_root = Path(repo_root)
    maps = {}
    records = {}
    for path in sorted((repo_root / MAP_SOURCE).glob("*.json")):
        record = build_maps.read_json(path)
        records[record["id"]] = record
    portals_by_map = {}
    for path in sorted((repo_root / PORTAL_SOURCE).glob("*.json")):
        portal = build_maps.read_json(path)
        portals_by_map.setdefault(portal["map"], []).append(portal)
    missing = sorted(set(records) - set(MAP_HINTS))
    if missing:
        raise ValueError(f"atlas MAP_HINTS lacks map(s): {', '.join(missing)}")
    for map_id in sorted(records):
        maps[map_id] = map_hierarchy(map_id, records[map_id])
    waypoints = []
    for order, spec in enumerate(WAYPOINTS, start=1):
        record = records.get(spec["map"])
        if record is None or "layout" not in record:
            raise ValueError(f"waypoint {spec['id']} references missing layout map {spec['map']}")
        portals = portals_by_map.get(spec["map"], [])
        position = spec["position_xz"]
        if position is None or not waypoint_valid(record, portals, position[0], position[1],
                                                   [record["spawn_xz_m"]] +
                                                   [portal["position_xz"] for portal in portals]):
            position = choose_waypoint_position(record, portals, position)
        waypoints.append({
            "id": spec["id"], "map": spec["map"], "display_name": spec["display_name"],
            "summary": spec["summary"], "position_xz": [round(position[0], 2), round(position[1], 2)],
            "radius_m": 2.2, "unlock": dict(spec["unlock"]), "order": order,
        })
    return {"schema_version": 1, "world": WORLD, "maps": maps, "waypoints": waypoints, "travel": TRAVEL}


def write_atlas(repo_root=ROOT, output=None):
    repo_root = Path(repo_root)
    data = build_atlas(repo_root)
    target = repo_root / (output or ATLAS_PATH)
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(json.dumps(data, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=ROOT)
    parser.add_argument("--output", type=Path, default=None)
    args = parser.parse_args()
    data = write_atlas(args.repo_root, args.output)
    print(json.dumps({"maps": len(data["maps"]), "waypoints": len(data["waypoints"])}, sort_keys=True))


if __name__ == "__main__":
    main()
