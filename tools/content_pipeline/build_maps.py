"""Validate authoring data and compile separate client and server map bundles."""

import argparse
import hashlib
import json
import math
import tempfile
from collections import deque
from pathlib import Path

from jsonschema import Draft202012Validator
from jsonschema.exceptions import SchemaError, ValidationError

from minimap import world_to_px

import inventory_content


def unique_properties(pairs):
    properties = {}
    for key, value in pairs:
        if key in properties:
            raise ValueError(f"duplicate JSON property: {key}")
        properties[key] = value
    return properties


def invalid_constant(token):
    raise ValueError(f"non-JSON constant: {token}")


def read_json(path):
    try:
        return json.loads(
            path.read_text(encoding="utf-8"),
            object_pairs_hook=unique_properties,
            parse_constant=invalid_constant,
        )
    except ValueError as exc:
        raise ValueError(f"{path}: {exc}") from exc


def json_bytes(data):
    return (json.dumps(data, ensure_ascii=False, sort_keys=True, indent=2, allow_nan=False) + "\n").encode("utf-8")


def write_bundle(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=path.parent) as staging:
        tmp = Path(staging) / path.name
        tmp.write_bytes(json_bytes(data))
        tmp.replace(path)


def load_manifests(manifest_path):
    path = Path(manifest_path)
    paths = sorted(path.glob("*.json")) if path.is_dir() else [path]
    manifests = {}
    for manifest_file in paths:
        manifest = read_json(manifest_file)
        if not isinstance(manifest, dict) or not {"id", "file", "sha256"} <= set(manifest):
            raise ValueError(f"{manifest_file}: invalid asset manifest")
        if manifest["id"] in manifests:
            raise ValueError(f"{manifest_file}: duplicate asset manifest {manifest['id']}")
        manifests[manifest["id"]] = manifest
    if not manifests:
        raise ValueError(f"{path}: no asset manifests")
    return manifests


def resolve_asset(asset_id, manifests, asset_dir):
    if asset_id not in manifests:
        raise ValueError(f"missing asset {asset_id}")
    manifest = manifests[asset_id]
    filename = manifest["file"]
    if Path(filename).name != filename or not filename.endswith(".glb"):
        raise ValueError(f"invalid asset filename {filename!r}")
    target = Path(asset_dir) / filename
    if not target.is_file():
        raise ValueError(f"{filename}: GLB is missing")
    digest = hashlib.sha256(target.read_bytes()).hexdigest()
    if digest != manifest["sha256"]:
        raise ValueError(f"{filename}: GLB does not match its asset manifest")
    return f"res://assets/generated/{filename}", digest


def point_in_polygon(x, z, polygon):
    inside = False
    count = len(polygon)
    for index in range(count):
        x1, z1 = polygon[index]
        x2, z2 = polygon[(index + 1) % count]
        if (z1 > z) != (z2 > z):
            cross = x1 + (z - z1) * (x2 - x1) / (z2 - z1)
            if x < cross:
                inside = not inside
    return inside


def point_segment_distance(px, pz, ax, az, bx, bz):
    dx, dz = bx - ax, bz - az
    length_sq = dx * dx + dz * dz
    if length_sq <= 1e-12:
        return math.hypot(px - ax, pz - az)
    t = max(0.0, min(1.0, ((px - ax) * dx + (pz - az) * dz) / length_sq))
    return math.hypot(px - (ax + dx * t), pz - (az + dz * t))


def polyline_distance(px, pz, points):
    return min(point_segment_distance(px, pz, *points[i], *points[i + 1])
               for i in range(len(points) - 1))


def polygon_distance(px, pz, polygon):
    return min(point_segment_distance(px, pz, *polygon[i], *polygon[(i + 1) % len(polygon)])
               for i in range(len(polygon)))


def blocker_distance(x, z, blocker):
    if blocker["kind"] == "circle":
        return math.hypot(x - blocker["center_xz"][0], z - blocker["center_xz"][1]) - blocker["radius_m"]
    cx, cz = blocker["center_xz"]
    sx, sz = blocker["size_xz"]
    dx = max(abs(x - cx) - sx * 0.5, 0.0)
    dz = max(abs(z - cz) - sz * 0.5, 0.0)
    return math.hypot(dx, dz)


def walkable_contains(layout, x, z, margin=0.0):
    for area in layout["walkable_areas"]:
        if "polygon_xz" in area:
            if point_in_polygon(x, z, area["polygon_xz"]):
                return True
        elif polyline_distance(x, z, area["points_xz"]) <= area["width_m"] * 0.5 + margin:
            return True
    return False


def sample_polyline(points, step=0.5):
    samples = []
    for index in range(len(points) - 1):
        ax, az = points[index]
        bx, bz = points[index + 1]
        length = math.hypot(bx - ax, bz - az)
        count = max(1, int(math.ceil(length / step)))
        for sample in range(count):
            t = sample / count
            samples.append((ax + (bx - ax) * t, az + (bz - az) * t))
    samples.append(tuple(points[-1]))
    return samples


def in_bounds(record, x, z, margin=0.0):
    bx, bz = record["bounds_m"]
    return abs(x) <= bx * 0.5 + margin and abs(z) <= bz * 0.5 + margin


def validate_reachability(path, layout, record):
    step = 0.25
    bx, bz = record["bounds_m"]
    cols, rows = int(round(bx / step)), int(round(bz / step))
    radius = layout["character_radius_m"]
    origin_x, origin_z = -bx * 0.5, -bz * 0.5
    free = bytearray(cols * rows)

    def cell_range(x0, z0, x1, z1):
        ix0 = max(0, int(math.floor((x0 - origin_x) / step)))
        ix1 = min(cols - 1, int(math.floor((x1 - origin_x) / step)))
        iz0 = max(0, int(math.floor((z0 - origin_z) / step)))
        iz1 = min(rows - 1, int(math.floor((z1 - origin_z) / step)))
        return ix0, ix1, iz0, iz1

    # Rasterise each walkable primitive once, then carve solid blockers out of
    # the same grid. The result is identical to testing every cell, but stays
    # fast with large polygons and hundreds of prop blockers.
    for area in layout["walkable_areas"]:
        if "polygon_xz" in area:
            polygon = area["polygon_xz"]
            zs = [point[1] for point in polygon]
            iz0 = max(0, int(math.floor((min(zs) - origin_z) / step)))
            iz1 = min(rows - 1, int(math.floor((max(zs) - origin_z) / step)))
            for iz in range(iz0, iz1 + 1):
                cz = origin_z + (iz + 0.5) * step
                crossings = []
                for index in range(len(polygon)):
                    x1, z1 = polygon[index]
                    x2, z2 = polygon[(index + 1) % len(polygon)]
                    if (z1 > cz) != (z2 > cz):
                        crossings.append(x1 + (cz - z1) * (x2 - x1) / (z2 - z1))
                crossings.sort()
                row = iz * cols
                for pair in range(0, len(crossings) - 1, 2):
                    left, right = crossings[pair], crossings[pair + 1]
                    ix0 = max(0, int(math.ceil((left - origin_x) / step - 0.5)))
                    ix1 = min(cols - 1, int(math.ceil((right - origin_x) / step - 0.5)) - 1)
                    for ix in range(ix0, ix1 + 1):
                        free[row + ix] = 1
        else:
            points = area["points_xz"]
            half = area["width_m"] * 0.5
            for index in range(len(points) - 1):
                (ax, az), (bx, bz) = points[index], points[index + 1]
                ix0, ix1, iz0, iz1 = cell_range(min(ax, bx) - half, min(az, bz) - half,
                                               max(ax, bx) + half, max(az, bz) + half)
                for iz in range(iz0, iz1 + 1):
                    cz = origin_z + (iz + 0.5) * step
                    row = iz * cols
                    for ix in range(ix0, ix1 + 1):
                        if not free[row + ix] and point_segment_distance(
                                origin_x + (ix + 0.5) * step, cz, ax, az, bx, bz) <= half:
                            free[row + ix] = 1
    for blocker in layout["blockers"]:
        cx, cz = blocker["center_xz"]
        extent = blocker["radius_m"] if blocker["kind"] == "circle" else max(blocker["size_xz"]) * 0.5
        reach = extent + radius + step
        ix0, ix1, iz0, iz1 = cell_range(cx - reach, cz - reach, cx + reach, cz + reach)
        for iz in range(iz0, iz1 + 1):
            pz = origin_z + (iz + 0.5) * step
            row = iz * cols
            for ix in range(ix0, ix1 + 1):
                index = row + ix
                if free[index] and blocker_distance(origin_x + (ix + 0.5) * step, pz, blocker) <= radius + 1e-6:
                    free[index] = 0

    def cell_center(ix, iz):
        return origin_x + (ix + 0.5) * step, origin_z + (iz + 0.5) * step

    def nearest_free_cell(x, z, search=2):
        ix0 = int((x - origin_x) / step)
        iz0 = int((z - origin_z) / step)
        best = None
        for dz in range(-search, search + 1):
            for dx in range(-search, search + 1):
                ix, iz = ix0 + dx, iz0 + dz
                if not (0 <= ix < cols and 0 <= iz < rows):
                    continue
                if not free[iz * cols + ix]:
                    continue
                cx, cz = cell_center(ix, iz)
                distance = math.hypot(cx - x, cz - z)
                if distance > 0.75:
                    continue
                if best is None or distance < best[0]:
                    best = (distance, ix, iz)
        return None if best is None else (best[1], best[2])

    start = nearest_free_cell(*record["spawn_xz_m"])
    if start is None:
        raise ValueError(f"{path}: layout: spawn is not in free walkable space")
    visited = bytearray(cols * rows)
    queue = deque([start])
    visited[start[1] * cols + start[0]] = 1
    while queue:
        ix, iz = queue.popleft()
        for dx, dz in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            nx, nz = ix + dx, iz + dz
            if not (0 <= nx < cols and 0 <= nz < rows):
                continue
            index = nz * cols + nx
            if visited[index] or not free[index]:
                continue
            visited[index] = 1
            queue.append((nx, nz))

    def reachable(x, z):
        ix0 = int((x - origin_x) / step)
        iz0 = int((z - origin_z) / step)
        for dz in range(-2, 3):
            for dx in range(-2, 3):
                ix, iz = ix0 + dx, iz0 + dz
                if not (0 <= ix < cols and 0 <= iz < rows):
                    continue
                if not visited[iz * cols + ix]:
                    continue
                cx, cz = cell_center(ix, iz)
                if math.hypot(cx - x, cz - z) <= 0.6:
                    return True
        return False

    targets = []
    for anchor in layout["anchors"]:
        targets.append((anchor["id"], anchor["position_xz"]))
    for landmark in layout["landmarks"]:
        targets.append((landmark["id"] + ".approach", landmark["approach_xz"]))
    for slot in layout["slots"]:
        targets.append((slot["id"], slot["position_xz"]))
    for label, point in targets:
        if not reachable(*point):
            raise ValueError(f"{path}: layout: {label} at {point} is not reachable from spawn")


def validate_layout(path, record, manifests, asset_dir):
    layout = record["layout"]
    kind = layout.get("kind", "legacy")
    assets = {}

    def fail(message):
        raise ValueError(f"{path}: layout: {message}")

    def check(condition, message):
        if not condition:
            fail(message)

    # Unique logical IDs across every placed collection.
    arena = layout.get("boss_arena")
    identifiers = [layout["safe_zone"]["id"]]
    if arena is not None:
        identifiers.append(arena["id"])
    for collection in ("walkable_areas", "blockers", "anchors", "landmarks", "roads", "slots", "occluders", "routes", "portals"):
        identifiers.extend(entry["id"] for entry in layout.get(collection, []))
    seen = set()
    for identifier in identifiers:
        check(identifier not in seen, f"duplicate logical ID {identifier}")
        seen.add(identifier)

    for x, z in layout["safe_zone"]["polygon_xz"]:
        check(in_bounds(record, x, z), f"safe zone point {[x, z]} lies outside bounds")
    check(len(layout["safe_zone"]["polygon_xz"]) >= 4, "safe zone needs a closed polygon")
    spawn = record["spawn_xz_m"]
    check(point_in_polygon(spawn[0], spawn[1], layout["safe_zone"]["polygon_xz"]),
          "spawn must lie inside the camp safe zone")

    for area in layout["walkable_areas"]:
        if "polygon_xz" in area:
            for x, z in area["polygon_xz"]:
                check(in_bounds(record, x, z), f"{area['id']} point {[x, z]} lies outside bounds")
        else:
            for x, z in area["points_xz"]:
                check(in_bounds(record, x, z), f"{area['id']} point {[x, z]} lies outside bounds")
    check(walkable_contains(layout, spawn[0], spawn[1], 0.01), "spawn must lie in a walkable area")

    radius = layout["character_radius_m"]
    for blocker in layout["blockers"]:
        cx, cz = blocker["center_xz"]
        check(in_bounds(record, cx, cz), f"{blocker['id']} center lies outside bounds")
        if blocker["kind"] == "circle":
            check(in_bounds(record, cx, cz, blocker["radius_m"] + 0.01),
                  f"{blocker['id']} exceeds map bounds")
        else:
            sx, sz = blocker["size_xz"]
            check(in_bounds(record, cx, cz, max(sx, sz) * 0.5 + 0.01),
                  f"{blocker['id']} exceeds map bounds")

    anchors = {anchor["id"]: anchor for anchor in layout["anchors"]}
    roles = {}
    for anchor in layout["anchors"]:
        x, z = anchor["position_xz"]
        check(in_bounds(record, x, z), f"{anchor['id']} lies outside bounds")
        check(walkable_contains(layout, x, z, 0.05), f"{anchor['id']} is not on walkable ground")
        if "facing_xz" in anchor:
            check(math.hypot(*anchor["facing_xz"]) > 0.1, f"{anchor['id']} facing vector is zero")
        roles[anchor["role"]] = roles.get(anchor["role"], 0) + 1
    check(roles.get("spawn", 0) == 1, "layout needs exactly one spawn anchor")
    check(roles.get("return", 0) >= 1, "layout needs at least one return anchor")
    check(roles.get("gate", 0) >= 2, "layout needs two gate anchors")
    check(roles.get("junction", 0) >= 1, "layout needs a junction anchor")
    spawn_anchor = next(anchor for anchor in layout["anchors"] if anchor["role"] == "spawn")
    check(math.hypot(spawn_anchor["position_xz"][0] - spawn[0], spawn_anchor["position_xz"][1] - spawn[1]) <= 0.01,
          "spawn anchor must match spawn_xz_m")

    entry_anchors = {}
    ax = az = half_x = half_z = 0.0
    if arena is not None:
        check(all(abs(size - 24.0) <= 2.0 for size in arena["size_m"]),
              f"boss arena size {arena['size_m']} must stay near 24 x 24 m")
        ax, az = arena["center_xz"]
        half_x, half_z = arena["size_m"][0] * 0.5, arena["size_m"][1] * 0.5
        check(in_bounds(record, ax - half_x, az - half_z) and in_bounds(record, ax + half_x, az + half_z),
              "boss arena lies outside map bounds")
        check(len(arena["entry_anchor_ids"]) >= 2, "boss arena needs at least two entry anchors")
        for entry_id in arena["entry_anchor_ids"]:
            check(entry_id in anchors, f"boss arena references unknown {entry_id}")
            anchor = anchors[entry_id]
            check(anchor["role"] == "arena_entry", f"{entry_id} must have role arena_entry")
            ex, ez = anchor["position_xz"]
            check(abs(ex - ax) <= half_x + 0.75 and abs(ez - az) <= half_z + 0.75,
                  f"{entry_id} must sit on the boss arena edge")
            check(walkable_contains(layout, ex, ez, 0.05), f"{entry_id} is not on walkable ground")
            entry_anchors[entry_id] = anchor

    roads_by_kind = {}
    for road in layout["roads"]:
        roads_by_kind.setdefault(road["kind"], []).append(road)
        for x, z in road["points_xz"]:
            check(in_bounds(record, x, z), f"{road['id']} point {[x, z]} lies outside bounds")
        for x, z in sample_polyline(road["points_xz"]):
            check(walkable_contains(layout, x, z, 0.05), f"{road['id']} leaves walkable ground at {[round(x, 2), round(z, 2)]}")
    for road_kind in ("camp", "main", "side"):
        check(len(roads_by_kind.get(road_kind, [])) >= 1, f"layout needs a {road_kind} road")
    main_roads = roads_by_kind["main"]
    side_roads = roads_by_kind["side"]
    junctions = [anchor for anchor in layout["anchors"] if anchor["role"] == "junction"]
    def road_distance_to_anchor(roads, anchor):
        return min(polyline_distance(anchor["position_xz"][0], anchor["position_xz"][1], road["points_xz"])
                   for road in roads)

    fork_found = any(road_distance_to_anchor(main_roads, anchor) <= 0.75
                     and road_distance_to_anchor(side_roads, anchor) <= 0.75
                     for anchor in junctions)
    check(fork_found, "main and side roads must meet at a junction anchor")
    if arena is not None:
        main_entries = {entry_id for entry_id, anchor in entry_anchors.items()
                        if min(polyline_distance(anchor["position_xz"][0], anchor["position_xz"][1], road["points_xz"])
                               for road in main_roads) <= 0.75}
        side_entries = {entry_id for entry_id, anchor in entry_anchors.items()
                        if min(polyline_distance(anchor["position_xz"][0], anchor["position_xz"][1], road["points_xz"])
                               for road in side_roads) <= 0.75}
        check(bool(main_entries), "main road must reach a boss arena entry anchor")
        check(bool(side_entries), "side road must reach a boss arena entry anchor")
        check(any(first != second for first in main_entries for second in side_entries),
              "main and side loops must approach the boss arena through distinct entries")

    occluder_tags = set()
    for occluder in layout["occluders"]:
        occluder_tags.update(occluder["tags"])
        x, z = occluder["position_xz"]
        check(in_bounds(record, x, z), f"{occluder['id']} lies outside bounds")
        check(in_bounds(record, x, z, occluder["radius_m"] + 0.05), f"{occluder['id']} exceeds map bounds")

    for blocker in layout["blockers"]:
        if "occlusion_tag" in blocker:
            check(blocker["occlusion_tag"] in occluder_tags,
                  f"{blocker['id']} uses undeclared occlusion tag {blocker['occlusion_tag']}")

    landmark_kinds = {}
    for landmark in layout["landmarks"]:
        x, z = landmark["position_xz"]
        px, pz = landmark["approach_xz"]
        check(in_bounds(record, x, z) and in_bounds(record, px, pz), f"{landmark['id']} lies outside bounds")
        check(walkable_contains(layout, px, pz, 0.05), f"{landmark['id']} approach is not on walkable ground")
        for blocker in layout["blockers"]:
            check(blocker_distance(px, pz, blocker) > radius + 1e-6,
                  f"{landmark['id']} approach is blocked by {blocker['id']}")
        for tag in landmark["occlusion_tags"]:
            check(tag in occluder_tags, f"{landmark['id']} uses undeclared occlusion tag {tag}")
        if "asset" in landmark:
            _, digest = resolve_asset(landmark["asset"], manifests, asset_dir)
            assets[landmark["asset"]] = digest
        landmark_kinds.setdefault(landmark["kind"], []).append(landmark)
    check(len(landmark_kinds.get("gate", [])) >= 1, "layout needs a gate landmark")
    if kind == "legacy":
        check(len(landmark_kinds.get("altar", [])) >= 1, "layout needs a root-crown altar landmark")

    for route in layout["routes"]:
        for x, z in route["points_xz"]:
            check(in_bounds(record, x, z), f"{route['id']} point {[x, z]} lies outside bounds")
        for x, z in sample_polyline(route["points_xz"]):
            check(walkable_contains(layout, x, z, 0.05),
                  f"{route['id']} leaves walkable ground at {[round(x, 2), round(z, 2)]}")
            for blocker in layout["blockers"]:
                check(blocker_distance(x, z, blocker) > radius + 1e-6,
                      f"{route['id']} at {[round(x, 2), round(z, 2)]} collides with {blocker['id']}")
    route_kinds = {route["kind"] for route in layout["routes"]}
    required_routes = ("exit", "return") if kind == "city" else ("exit", "return", "loop_main", "loop_side")
    for required in required_routes:
        check(required in route_kinds, f"routes must include kind {required}")

    encounter_slots = []
    boss_slots = []
    for slot in layout["slots"]:
        x, z = slot["position_xz"]
        check(in_bounds(record, x, z), f"{slot['id']} lies outside bounds")
        check(walkable_contains(layout, x, z, 0.05), f"{slot['id']} is not on walkable ground")
        for blocker in layout["blockers"]:
            check(blocker_distance(x, z, blocker) > radius + 1e-6, f"{slot['id']} overlaps {blocker['id']}")
        roam_points = slot.get("roam_points_xz", [])
        if roam_points:
            check(slot["kind"] == "boss", f"{slot['id']} roam_points_xz are only valid on boss slots")
            for index, point in enumerate(roam_points):
                rx, rz = point
                check(in_bounds(record, rx, rz), f"{slot['id']} roam point {index} lies outside bounds")
                check(walkable_clear(layout, rx, rz, radius), f"{slot['id']} roam point {index} is not clear walkable ground")
                check(point_in_polygon(rx, rz, layout["safe_zone"]["polygon_xz"]) is False,
                      f"{slot['id']} roam point {index} must sit outside the safe zone")
                for blocker in layout["blockers"]:
                    check(blocker_distance(rx, rz, blocker) > radius + 0.2,
                          f"{slot['id']} roam point {index} overlaps {blocker['id']}")
        total = 0
        for entry in slot["roster"]:
            _, digest = resolve_asset(entry["asset"], manifests, asset_dir)
            assets[entry["asset"]] = digest
            total += entry["count"]
        if slot["kind"] == "encounter":
            check(3 <= total <= 5, f"{slot['id']} encounter group must contain 3-5 monsters, got {total}")
            encounter_slots.append(slot)
        elif slot["kind"] == "boss":
            check(total == 1, f"{slot['id']} boss slot must contain exactly one boss, got {total}")
            if arena is not None:
                check(abs(x - ax) <= half_x and abs(z - az) <= half_z, f"{slot['id']} must lie inside the boss arena")
            boss_slots.append(slot)
    if kind == "city":
        check(not encounter_slots and not boss_slots, "city layouts must not place hostile monster slots")
        check(arena is None, "city layouts must not declare a boss arena")
    elif kind == "wild":
        check(arena is None, "wild layouts use roaming boss slots instead of a fixed boss arena")
        check(len(boss_slots) >= 1, "wild layouts need at least one field boss slot")
        check(len(encounter_slots) >= 4, "wild layouts need at least four encounter slots")
        check(len([slot for slot in encounter_slots if slot.get("first_encounter")]) <= 1,
              "layout can mark at most one first_encounter slot")
    elif kind == "dungeon":
        check(len(boss_slots) == (1 if arena is not None else 0),
              "dungeon floors need one boss slot exactly when they have a boss arena")
        check(len(encounter_slots) >= 2, "dungeon layouts need at least two encounter slots")
        check(len([slot for slot in encounter_slots if slot.get("first_encounter")]) == 1,
              "dungeon layouts need exactly one first_encounter slot")
    else:
        check(len(boss_slots) == 1, "layout needs exactly one boss slot")
        check(len(encounter_slots) >= 2, "layout needs at least two encounter slots")
    if kind in ("legacy", "dungeon") and arena is not None:
        first_slots = [slot for slot in encounter_slots if slot.get("first_encounter")]
        if kind == "legacy":
            check(len(first_slots) == 1, "layout needs exactly one first_encounter slot")
        if first_slots:
            gate_distance = min(math.hypot(first_slots[0]["position_xz"][0] - landmark["position_xz"][0],
                                           first_slots[0]["position_xz"][1] - landmark["position_xz"][1])
                                for landmark in landmark_kinds["gate"])
            if kind == "legacy":
                check(18.0 <= gate_distance <= 24.0,
                      f"first encounter is {gate_distance:.2f} m from the gate; expected 18-24 m")
    for slot in encounter_slots:
        distances = [math.hypot(slot["position_xz"][0] - other["position_xz"][0],
                                slot["position_xz"][1] - other["position_xz"][1])
                     for other in encounter_slots if other is not slot]
        nearest = min(distances) if distances else 0.0
        if kind == "legacy":
            check(12.0 <= nearest <= 18.0,
                  f"{slot['id']} nearest encounter group is {nearest:.2f} m away; expected 12-18 m")
        else:
            check(nearest >= 8.0,
                  f"{slot['id']} nearest encounter group is {nearest:.2f} m away; expected at least 8 m")
        check(slot["group_radius_m"] <= nearest * 0.5 + 1e-6,
              f"{slot['id']} group radius overlaps a neighbouring group")

    minimap = layout["minimap"]
    bx, bz = record["bounds_m"]
    scale = minimap["meters_per_px"]
    check(abs(minimap["width_px"] * scale - bx) <= 0.01, "minimap width_px * meters_per_px must equal map width")
    check(abs(minimap["height_px"] * scale - bz) <= 0.01, "minimap height_px * meters_per_px must equal map height")
    origin = minimap["origin_px"]
    check(abs(origin[0] - minimap["width_px"] * 0.5) <= 0.01 and abs(origin[1] - minimap["height_px"] * 0.5) <= 0.01,
          "minimap origin_px must be the canvas centre for the centred map frame")
    expected_bearings = {
        "north": [0.0, -bz * 0.5],
        "south": [0.0, bz * 0.5],
        "west": [-bx * 0.5, 0.0],
        "east": [bx * 0.5, 0.0],
    }
    for name, expected_world in expected_bearings.items():
        anchor = minimap["bearing_anchors"][name]
        world = anchor["world_xz"]
        check(all(abs(world[axis] - expected_world[axis]) <= 1e-3 for axis in range(2)),
              f"minimap {name} bearing anchor does not match the map edge")
        expected_px = world_to_px(layout, expected_world)
        check(all(abs(anchor["px"][axis] - expected_px[axis]) <= 0.05 for axis in range(2)),
              f"minimap {name} bearing anchor pixel does not match the world transform")

    camera = layout["camera"]
    check(abs(camera["azimuth_deg"] - 35.0) <= 0.01, "camera must keep the fixed 35 degree azimuth")
    check(50.0 <= camera["pitch_deg"] <= 65.0, "camera pitch must stay in the 50-65 degree high-oblique band")
    hero_projection = 1.66 * math.cos(math.radians(camera["pitch_deg"]))
    for key in ("follow_span_m", "crowded_span_m", "zoom_min_span_m", "zoom_max_span_m"):
        occupancy = hero_projection / camera[key]
        check(0.06 - 1e-6 <= occupancy <= 0.09 + 1e-6,
              f"{key} puts the 1.66 m hero at {occupancy * 100:.2f}% of viewport height; expected 6-9%")
    check(camera["zoom_min_span_m"] <= camera["follow_span_m"] <= camera["crowded_span_m"] <= camera["zoom_max_span_m"],
          "camera spans must satisfy zoom_min <= follow <= crowded <= zoom_max")
    check(camera["review_span_m"] >= camera["zoom_max_span_m"], "review_span_m must allow a wider map review frame")
    check(1.05 <= camera["zoom_step"] <= 1.3, "zoom_step must stay within 1.05-1.3")
    check(3.0 <= camera["follow_damping"] <= 20.0, "follow_damping must stay within 3-20")
    check(0.0 <= camera["dead_zone_m"] <= 1.5, "dead_zone_m must stay within 0-1.5 m")
    check(0.0 <= camera["look_ahead_m"] <= 4.0, "look_ahead_m must stay within 0-4 m")
    check(0.0 <= camera["target_bias"] <= 0.35 and 0.0 <= camera["max_target_bias_m"] <= 6.0,
          "target framing bias must stay within policy bounds")
    check(0.0 <= camera["bounds_margin_m"] <= 2.0, "bounds_margin_m must stay within 0-2 m")
    check(20.0 <= camera["lod0_min_pixel_height"] <= 96.0, "lod0_min_pixel_height must stay within 20-96 px")
    check(0.8 <= camera["cutaway_radius_m"] <= 4.0 and 0.0 <= camera["cutaway_cone"] <= 0.35
          and 4.0 <= camera["cutaway_reach_m"] <= 18.0 and 0.0 <= camera["cutaway_strength"] <= 1.0,
          "local cutaway parameters must stay within policy bounds")
    check(camera["occlusion_policy_order"] == ["composition_placement", "camera_height", "local_cutaway"],
          "occlusion_policy_order must keep placement before camera height before local cutaway")
    # The widest automatic frame at the 20:9 test aspect must fit inside the
    # server interest radius so remote players/monsters do not pop at the edges.
    corner = math.hypot(camera["zoom_max_span_m"] * (20.0 / 9.0) * 0.5,
                        camera["zoom_max_span_m"] / math.cos(math.radians(camera["pitch_deg"])) * 0.5)
    check(record["interest_radius_m"] + 1e-6 >= corner,
          f"interest_radius_m {record['interest_radius_m']} does not cover the 20:9 max-zoom corner radius {corner:.2f} m")

    for portal in layout.get("portals", []):
        x, z = portal["position_xz"]
        check(in_bounds(record, x, z), f"{portal['id']} lies outside bounds")
        check(walkable_contains(layout, x, z, 0.05), f"{portal['id']} is not on walkable ground")
        if kind in ("legacy", "city"):
            check(point_in_polygon(x, z, layout["safe_zone"]["polygon_xz"]),
                  f"{portal['id']} must sit inside the safe zone")
        for blocker in layout["blockers"]:
            check(blocker_distance(x, z, blocker) > radius + 0.2, f"{portal['id']} overlaps {blocker['id']}")

    validate_reachability(path, layout, record)
    return assets

def walkable_clear(layout, x, z, margin=0.0):
    for area in layout["walkable_areas"]:
        if "polygon_xz" in area:
            polygon = area["polygon_xz"]
            if point_in_polygon(x, z, polygon) and polygon_distance(x, z, polygon) >= margin:
                return True
        elif polyline_distance(x, z, area["points_xz"]) <= area["width_m"] * 0.5 - margin:
            return True
    return False


def validate_monster_schema(record, schema, path):
    try:
        schema.validate(record)
    except ValidationError as exc:
        raise ValueError(f"{path}:{exc.json_path}: {exc.message}") from exc


def load_skill_content(schema_dir, skill_dir):
    if skill_dir is None:
        return {}
    schema = Draft202012Validator(read_json(schema_dir / "skill.schema.json"))
    Draft202012Validator.check_schema(schema.schema)
    skills = {}
    for path in sorted(Path(skill_dir).glob("*.json")):
        record = read_json(path)
        try:
            schema.validate(record)
        except ValidationError as exc:
            raise ValueError(f"{path}:{exc.json_path}: {exc.message}") from exc
        if record["id"] != "skill." + path.stem:
            raise ValueError(f"{path}: id {record['id']!r} must match file name")
        if record["id"] in skills:
            raise ValueError(f"{path}: duplicate skill ID {record['id']}")
        if "cast_ticks" in record and "impact_ticks" in record and \
                record["impact_ticks"] >= record["cast_ticks"]:
            raise ValueError(f"{path}: impact_ticks must be less than cast_ticks")
        skills[record["id"]] = record
    return skills


def load_combat_content(schema_dir, monster_dir, combat_dir, manifests, asset_dir, maps, skills=None, *, check_assets=True, include_embermoon=True):
    if monster_dir is None or combat_dir is None:
        raise ValueError("combat and monster sources must be provided together")
    skill_records = skills or {}
    monster_schema = Draft202012Validator(read_json(schema_dir / "monster.schema.json"))
    combat_schema = Draft202012Validator(read_json(schema_dir / "combat.schema.json"))
    Draft202012Validator.check_schema(monster_schema.schema)
    Draft202012Validator.check_schema(combat_schema.schema)

    monsters = {}
    for path in sorted(Path(monster_dir).glob("*.json")):
        record = read_json(path)
        validate_monster_schema(record, monster_schema, path)
        if record["id"] != "monster." + path.stem:
            raise ValueError(f"{path}: id {record['id']!r} must match file name")
        if record["id"] in monsters:
            raise ValueError(f"{path}: duplicate monster ID {record['id']}")
        if check_assets:
            resolve_asset(record["asset"], manifests, asset_dir)
        stats = record["stats"]
        if stats["leash_radius_m"] <= stats["aggro_radius_m"]:
            raise ValueError(f"{path}: stats: leash_radius_m must exceed aggro_radius_m")
        if stats["attack_radius_m"] < stats["attack_range_m"]:
            raise ValueError(f"{path}: stats: attack_radius_m must reach attack_range_m")
        if stats["attack_range_m"] <= stats["body_radius_m"]:
            raise ValueError(f"{path}: stats: attack_range_m must exceed body_radius_m")
        if stats["standoff_radius_m"] < stats["body_radius_m"]:
            raise ValueError(f"{path}: stats: standoff_radius_m must reach body_radius_m")
        if stats["standoff_radius_m"] > stats["attack_range_m"]:
            raise ValueError(f"{path}: stats: standoff_radius_m must not exceed attack_range_m")
        shape = stats.get("shape", "cone")
        if shape == "ring" and stats["attack_half_angle_deg"] < 175.0:
            raise ValueError(f"{path}: stats: ring attacks need attack_half_angle_deg 180")
        if shape == "cone" and stats["attack_half_angle_deg"] >= 90.0:
            raise ValueError(f"{path}: stats: cone attacks must stay below 90 degrees")
        boss = record.get("boss")
        if boss:
            has_nova = "nova_every_attacks" in boss
            for key in ("nova_radius_m", "nova_damage_multiplier"):
                if has_nova and key not in boss:
                    raise ValueError(f"{path}: boss.{key} is required with nova_every_attacks")
            if has_nova and boss["nova_radius_m"] < stats["attack_range_m"]:
                raise ValueError(f"{path}: boss.nova_radius_m must reach attack_range_m")
        monsters[record["id"]] = record
    if not monsters:
        raise ValueError(f"{monster_dir}: no monster definitions")

    client_profiles = {}
    server_profiles = {}
    ecology = {}
    pack = Path(combat_dir) / "embermoon" / "ecology.json"
    if include_embermoon and pack.exists():
        rules = read_json(pack)
        elite, rare = rules["elite_percent"], rules["rare_percent"]
        if not (type(elite) is int and type(rare) is int and 0 < rare < elite and rare + elite <= 100):
            raise ValueError("Invalid Embermoon spawn probabilities")
        for role, ids in rules["roles"].items():
            boss = role in ("procession", "miasma", "foundry", "ravens", "eclipse")
            if not boss and role not in ("guard", "hunter", "caster", "captain"):
                raise ValueError(f"Invalid Embermoon role {role}")
            for mid in ids:
                if mid in ecology or mid not in monsters or ("boss" in monsters[mid]) != boss:
                    raise ValueError(f"Invalid ecology monster {mid}")
                ecology[mid] = dict(role=role) if boss else dict(role=role, elite=elite, rare=rare)
    for path in sorted(Path(combat_dir).glob("*.json")):
        record = read_json(path)
        try:
            combat_schema.validate(record)
        except ValidationError as exc:
            raise ValueError(f"{path}:{exc.json_path}: {exc.message}") from exc
        if record["id"] != "combat." + path.stem:
            raise ValueError(f"{path}: id {record['id']!r} must match file name")
        map_id = record["map"]
        if map_id not in maps:
            raise ValueError(f"{path}: unknown map {map_id}")
        if map_id in server_profiles:
            raise ValueError(f"{path}: duplicate combat profile for {map_id}")
        source_map = maps[map_id]
        layout = source_map.get("layout")
        if not layout:
            raise ValueError(f"{path}: map {map_id} has no layout")
        player = record["player"]
        if player["impact_ticks"] >= player["swing_ticks"]:
            raise ValueError(f"{path}: player.impact_ticks must be less than swing_ticks")
        if player["attack_range_m"] <= layout["character_radius_m"]:
            raise ValueError(f"{path}: player.attack_range_m must exceed character_radius_m")
        if player["target_select_range_m"] < player["attack_range_m"]:
            raise ValueError(f"{path}: player.target_select_range_m must reach attack_range_m")

        asset_to_monster = {}
        for asset_id, monster_id in record["monster_assets"].items():
            if check_assets:
                resolve_asset(asset_id, manifests, asset_dir)
            if monster_id not in monsters:
                raise ValueError(f"{path}: monster_assets[{asset_id}] references unknown {monster_id}")
            if monsters[monster_id]["asset"] != asset_id:
                raise ValueError(f"{path}: monster_assets[{asset_id}] points to {monster_id} with asset {monsters[monster_id]['asset']}")
            if player["attack_range_m"] <= monsters[monster_id]["stats"]["standoff_radius_m"]:
                raise ValueError(f"{path}: player.attack_range_m must exceed {monster_id} standoff_radius_m")
            asset_to_monster[asset_id] = monster_id

        safe = bool(record.get("safe", False))
        encounter_slots = [slot for slot in layout["slots"] if slot["kind"] == "encounter"]
        if not encounter_slots and not safe:
            raise ValueError(f"{path}: map {map_id} has no encounter slots")
        if safe and layout["slots"]:
            raise ValueError(f"{path}: safe combat profiles cannot place monster slots")
        spawns = []
        for slot in layout["slots"]:
            roster_assets = [entry["asset"] for entry in slot["roster"]]
            mapped = [asset_id in asset_to_monster for asset_id in roster_assets]
            if slot["kind"] == "boss" and not any(mapped):
                # A boss arena stays empty until the combat profile activates it by mapping its roster.
                continue
            cx, cz = slot["position_xz"]
            radius = slot["group_radius_m"]
            index = 0
            for entry in slot["roster"]:
                asset_id = entry["asset"]
                if asset_id not in asset_to_monster:
                    raise ValueError(f"{path}: {slot['id']} roster asset {asset_id} has no monster mapping")
                monster_id = asset_to_monster[asset_id]
                for _ in range(entry["count"]):
                    defn = monsters[monster_id]
                    angle = index * 2.39996 + cx * 0.7 + cz * 0.3
                    if slot["kind"] == "boss":
                        preferred = (cx, cz)
                    else:
                        preferred = (cx + math.cos(angle) * radius * 0.62, cz + math.sin(angle) * radius * 0.62)
                    roam = slot.get("roam_points_xz", [])
                    if slot["kind"] == "boss" and roam:
                        x, z = round(roam[0][0], 3), round(roam[0][1], 3)
                        spawns.append({
                            "id": f"actor.{slot['id'].removeprefix('slot.')}.{index}",
                            "monster": monster_id,
                            "slot": slot["id"],
                            "x": x,
                            "z": z,
                            "roam_points_xz": [[round(px, 3), round(pz, 3)] for px, pz in roam],
                        })
                        index += 1
                        continue
                    steps = int(radius / 0.25)
                    candidates = []
                    for ix in range(-steps, steps + 1):
                        for iz in range(-steps, steps + 1):
                            x, z = round(cx + ix * 0.25, 3), round(cz + iz * 0.25, 3)
                            if math.hypot(x - cx, z - cz) > radius + 1e-9:
                                continue
                            if not walkable_clear(layout, x, z, layout["character_radius_m"]):
                                continue
                            if any(blocker_distance(x, z, blocker) <= layout["character_radius_m"] + 0.2
                                   for blocker in layout["blockers"]):
                                continue
                            if any(math.hypot(x - spawn["x"], z - spawn["z"]) <
                                   max(0.8, 0.9 * (defn["stats"]["body_radius_m"] + monsters[spawn["monster"]]["stats"]["body_radius_m"]))
                                   for spawn in spawns):
                                continue
                            candidates.append((math.hypot(x - preferred[0], z - preferred[1]),
                                               math.hypot(x - cx, z - cz), x, z))
                    if not candidates:
                        raise ValueError(f"{path}: layout: {slot['id']} cannot place {monster_id} on free walkable ground")
                    candidates.sort()
                    _, _, x, z = candidates[0]
                    spawns.append({
                        "id": f"actor.{slot['id'].removeprefix('slot.')}.{index}",
                        "monster": monster_id,
                        "slot": slot["id"],
                        "x": x,
                        "z": z,
                    })
                    index += 1

        return_anchor = next(anchor for anchor in layout["anchors"] if anchor["role"] == "return")
        navigation = {
            "character_radius_m": layout["character_radius_m"],
            "return_xz": return_anchor["position_xz"],
            "safe_zone": layout["safe_zone"]["polygon_xz"],
            "walkable_areas": [
                {"kind": "polygon", "points_xz": area["polygon_xz"]} if "polygon_xz" in area else
                {"kind": "corridor", "points_xz": area["points_xz"], "width_m": area["width_m"]}
                for area in layout["walkable_areas"]
            ],
            "blockers": [
                {"kind": "circle", "center_xz": blocker["center_xz"], "radius_m": blocker["radius_m"]}
                if blocker["kind"] == "circle" else
                {"kind": "box", "center_xz": blocker["center_xz"], "size_xz": blocker["size_xz"]}
                for blocker in layout["blockers"]
            ],
        }
        used_monsters = sorted(set(record["monster_assets"].values()))
        used_skills = record.get("skills", [])
        for skill_id in used_skills:
            if skill_id not in skill_records:
                raise ValueError(f"{path}: references unknown skill {skill_id}")
        client_profiles[map_id] = {
            "id": record["id"],
            **({"random_spawn": True} if record.get("random_spawn") else {}),
            "player": {
                "max_hp": player["max_hp"],
                "target_select_range_m": player["target_select_range_m"],
                "swing_ticks": player["swing_ticks"],
                "respawn_ticks": player["respawn_ticks"],
            },
            "monsters": {
                monster_id: {
                    "display_name": monsters[monster_id]["display_name"],
                    "asset": monsters[monster_id]["asset"],
                    **({"ecology": {"role": ecology[monster_id]["role"]}}
                       if monster_id in ecology and map_id not in ("map.nightfall_ashroad", "map.crown_sanctum") else {}),
                    **({"boss": True} if "boss" in monsters[monster_id] else {}),
                    "telegraph": {
                        "ticks": monsters[monster_id]["timings"]["telegraph_ticks"],
                        "radius_m": monsters[monster_id]["stats"]["attack_radius_m"],
                        "half_angle_deg": monsters[monster_id]["stats"]["attack_half_angle_deg"],
                        "shape": monsters[monster_id]["stats"].get("shape", "cone"),
                        **({
                            key: monsters[monster_id]["boss"][key]
                            for key in ("nova_every_attacks", "nova_radius_m", "nova_damage_multiplier", "nova_bonus_ticks")
                            if key in monsters[monster_id].get("boss", {})
                        } if "boss" in monsters[monster_id] else {}),
                    },
                }
                for monster_id in used_monsters
            },
        }
        if safe:
            client_profiles[map_id]["safe"] = True
        if used_skills:
            client_profiles[map_id]["skills"] = {
                skill_id: {
                    "display_name": skill_records[skill_id]["display_name"],
                    "description": skill_records[skill_id]["description"],
                    "range_m": skill_records[skill_id]["range_m"],
                    "half_angle_deg": skill_records[skill_id]["half_angle_deg"],
                    "cast_ticks": skill_records[skill_id].get("cast_ticks", player["swing_ticks"]),
                    "cooldown_ticks": skill_records[skill_id]["cooldown_ticks"],
                }
                for skill_id in used_skills
            }
        server_profiles[map_id] = {
            "id": record["id"],
            "navigation": navigation,
            "player": player,
            **({"safe": True} if safe else {}),
            "monsters": {
                monster_id: {
                    "display_name": monsters[monster_id]["display_name"],
                    "stats": monsters[monster_id]["stats"],
                    **({"ecology": ecology[monster_id]} if monster_id in ecology and map_id not in ("map.nightfall_ashroad", "map.crown_sanctum") else {}),
                    "timings": monsters[monster_id]["timings"],
                    **({"boss": monsters[monster_id]["boss"]} if "boss" in monsters[monster_id] else {}),
                    **({"on_hit_buff": monsters[monster_id]["on_hit_buff"]}
                       if "on_hit_buff" in monsters[monster_id] else {}),
                    **({"poise_max": monsters[monster_id]["poise_max"]}
                       if "poise_max" in monsters[monster_id] else {}),
                }
                for monster_id in used_monsters
            },
            "spawns": spawns,
            **({"random_spawn": True} if record.get("random_spawn") else {}),
        }
        if used_skills:
            server_profiles[map_id]["skills"] = {
                skill_id: {
                    "range_m": skill_records[skill_id]["range_m"],
                    "half_angle_deg": skill_records[skill_id]["half_angle_deg"],
                    "cast_ticks": skill_records[skill_id].get("cast_ticks", player["swing_ticks"]),
                    "impact_ticks": skill_records[skill_id].get("impact_ticks", player["impact_ticks"]),
                    "cooldown_ticks": skill_records[skill_id]["cooldown_ticks"],
                    "damage_percent": skill_records[skill_id]["damage_percent"],
                }
                for skill_id in used_skills
            }
    if not server_profiles:
        raise ValueError(f"{combat_dir}: no combat profiles")
    return client_profiles, server_profiles, monsters


EQUIPMENT_SLOTS = [
    {"key": "weapon", "category": "weapon", "label": "武器"},
    {"key": "helmet", "category": "helmet", "label": "头盔"},
    {"key": "armor", "category": "armor", "label": "衣服"},
    {"key": "necklace", "category": "necklace", "label": "项链"},
    {"key": "bracelet_1", "category": "bracelet", "label": "手镯·左"},
    {"key": "bracelet_2", "category": "bracelet", "label": "手镯·右"},
    {"key": "ring_1", "category": "ring", "label": "戒指·左"},
    {"key": "ring_2", "category": "ring", "label": "戒指·右"},
    {"key": "belt", "category": "belt", "label": "腰带"},
    {"key": "boots", "category": "boots", "label": "靴子"},
    {"key": "medal", "category": "medal", "label": "勋章"},
    {"key": "pendant", "category": "pendant", "label": "玉佩"},
]
# The artifact is tracked separately by the character progression rules.
SPECIAL_EQUIPMENT = (
    ("special_ring", "异戒", 2),
    ("legacy", "神兵传承", 1),
    ("seal", "世界印章", 1),
    ("soul_bone", "魂骨", 6),
    ("beast", "命兽", 3),
    ("relic", "文明遗器", 3),
    ("rune", "古代铭文", 4),
)
EQUIPMENT_SLOTS.extend(
    {"key": f"{category}_{index}", "category": category, "label": f"{label} {index}" if count > 1 else label}
    for category, label, count in SPECIAL_EQUIPMENT
    for index in range(1, count + 1)
)
ITEM_SLOTS = {slot["category"] for slot in EQUIPMENT_SLOTS}
DEFAULT_AFFIX_COUNTS = {"common": 0, "rare": 1, "epic": 2}


def load_affix_content(schema_dir, affix_dir):
    if affix_dir is None:
        return {}
    affix_schema = Draft202012Validator(read_json(schema_dir / "affix.schema.json"))
    Draft202012Validator.check_schema(affix_schema.schema)
    affixes = {}
    for path in sorted(Path(affix_dir).glob("*.json")):
        record = read_json(path)
        try:
            affix_schema.validate(record)
        except ValidationError as exc:
            raise ValueError(f"{path}:{exc.json_path}: {exc.message}") from exc
        if record["id"] != "affix." + path.stem:
            raise ValueError(f"{path}: id {record['id']!r} must match file name")
        if record["id"] in affixes:
            raise ValueError(f"{path}: duplicate affix ID {record['id']}")
        if record["min"] > record["max"]:
            raise ValueError(f"{path}: min must not exceed max")
        affixes[record["id"]] = record
    return affixes


EQUIPMENT_ONLY_FIELDS = (
    "slot", "attack_bonus", "defense_bonus", "max_hp_bonus", "tier", "level_req",
    "starter", "trade_peer", "affix_pool", "set_id", "fixed_affixes", "unique_effect",
)
INVENTORY_RULE_KEYS = ("currencies", "bag_expand", "salvage", "enhance", "affix_growth", "sets")
KNOWN_UNIQUE_EFFECTS = {
    "effect.reed_heart", "effect.moon_haste", "effect.still_night", "effect.frost_vow",
    "effect.vigil_seal", "effect.dawn_sigil", "effect.moon_stride",
}


def supply_kit_slots(items, supply_kit):
    """Slots occupied by a starting bag: starter + equipment + merged stacks."""
    equipment = 1
    stacks = {}
    for item_id in supply_kit:
        item = items[item_id]
        if item.get("kind", "equipment") != "equipment":
            stacks[item_id] = stacks.get(item_id, 0) + 1
        else:
            equipment += 1
    for item_id, count in stacks.items():
        stack_max = items[item_id]["stack_max"]
        equipment += (count + stack_max - 1) // stack_max
    return equipment


def validate_inventory_rules(path, record, items, base_capacity):
    rules = inventory_content.growth_rules()
    for key in INVENTORY_RULE_KEYS:
        if key in record:
            rules[key] = record[key]
    currencies = rules["currencies"]
    currency_ids = [entry["id"] for entry in currencies]
    if len(currency_ids) != len(set(currency_ids)):
        raise ValueError(f"{path}: duplicate currency id")
    if "gold" not in currency_ids:
        raise ValueError(f"{path}: currencies must include gold")
    known_currencies = set(currency_ids)
    for map_id, cost in enumerate(rules["bag_expand"]["costs"]):
        if any(key not in known_currencies for key in cost):
            raise ValueError(f"{path}: bag_expand cost {map_id} references unknown currency")
        if sum(cost.values()) <= 0:
            raise ValueError(f"{path}: bag_expand cost {map_id} must be positive")
    expand = rules["bag_expand"]
    if expand["max_capacity"] < base_capacity or expand["max_capacity"] > 400:
        raise ValueError(f"{path}: bag_expand max_capacity is out of range")
    if (expand["max_capacity"] - base_capacity) % expand["step"] != 0:
        raise ValueError(f"{path}: bag_expand max_capacity must align to base capacity and step")
    if len(expand["costs"]) != (expand["max_capacity"] - base_capacity) // expand["step"]:
        raise ValueError(f"{path}: bag_expand costs must match expansion steps")
    salvage = rules["salvage"]
    for rarity in ("common", "rare", "epic"):
        if rarity not in salvage:
            raise ValueError(f"{path}: salvage rule missing rarity {rarity}")
        rule = salvage[rarity]
        for currency in rule.get("currencies", {}):
            if currency not in known_currencies:
                raise ValueError(f"{path}: salvage {rarity} references unknown currency {currency}")
        for entry in rule["items"]:
            if entry["item"] not in items:
                raise ValueError(f"{path}: salvage {rarity} references unknown item {entry['item']}")
            if items[entry["item"]].get("kind") != "material":
                raise ValueError(f"{path}: salvage {rarity} item {entry['item']} is not a material")
    enhance = rules["enhance"]
    caps = enhance["cap_by_tier"]
    if caps != sorted(caps) or caps[0] < 0:
        raise ValueError(f"{path}: enhance cap_by_tier must be non-decreasing")
    if len(enhance["costs"]) < max(caps):
        raise ValueError(f"{path}: enhance costs must cover every tier cap")
    for level, cost in enumerate(enhance["costs"], start=1):
        for currency in cost.get("currencies", {}):
            if currency not in known_currencies:
                raise ValueError(f"{path}: enhance cost {level} references unknown currency {currency}")
        for entry in cost["items"]:
            if entry["item"] not in items:
                raise ValueError(f"{path}: enhance cost {level} references unknown item {entry['item']}")
            if items[entry["item"]].get("kind") != "material":
                raise ValueError(f"{path}: enhance cost {level} item {entry['item']} is not a material")
    growth_curves = rules.get("affix_growth", {})
    if set(growth_curves) != {"flat", "percent", "rate"}:
        raise ValueError(f"{path}: affix_growth must define flat, percent and rate curves")
    for curve, values in growth_curves.items():
        if len(values) != 10 or values[0] != 100 or any(b <= a for a, b in zip(values, values[1:])):
            raise ValueError(f"{path}: affix_growth.{curve} must be 10 strictly increasing multipliers starting at 100")
    sets = rules["sets"]
    assigned_sets = {}
    for item_id, item in items.items():
        set_id = item.get("set_id")
        if not set_id:
            continue
        if set_id not in sets:
            raise ValueError(f"{path}: item {item_id} references unknown set {set_id}")
        assigned_sets.setdefault(set_id, []).append(item_id)
    for set_id, set_rule in sets.items():
        if set_id not in assigned_sets:
            raise ValueError(f"{path}: set {set_id} has no equipment")
        pieces = [bonus["pieces"] for bonus in set_rule["bonuses"]]
        if pieces != sorted(set(pieces)):
            raise ValueError(f"{path}: set {set_id} bonuses must have unique ascending pieces")
        if pieces[-1] > len(assigned_sets[set_id]):
            raise ValueError(f"{path}: set {set_id} needs {pieces[-1]} pieces but has {len(assigned_sets[set_id])}")
        for bonus in set_rule["bonuses"]:
            if bonus.get("effect") == "ember_echo" and bonus.get("effect_params", {}).get("moonlight_gain_percent", 0) <= 0:
                raise ValueError(f"{path}: set {set_id} ember_echo needs moonlight_gain_percent")
            if bonus.get("effect") == "moon_resonance" and bonus.get("effect_params", {}).get("refund_percent", 0) <= 0:
                raise ValueError(f"{path}: set {set_id} moon_resonance needs refund_percent")
            if bonus.get("effect") == "crit_pursuit":
                params = bonus.get("effect_params", {})
                if (set(params) != {"crits", "window_ticks", "percent"}
                        or not 2 <= params["crits"] <= 10 or not 10 <= params["window_ticks"] <= 400
                        or not 10 <= params["percent"] <= 300):
                    raise ValueError(f"{path}: set {set_id} crit_pursuit needs crits, window_ticks and percent")
            if bonus.get("effect") == "night_retort":
                params = bonus.get("effect_params", {})
                if (set(params) != {"hits", "percent", "heal_percent"}
                        or not 2 <= params["hits"] <= 10 or not 20 <= params["percent"] <= 300
                        or not 1 <= params["heal_percent"] <= 20):
                    raise ValueError(f"{path}: set {set_id} night_retort needs hits, percent and heal_percent")
            if bonus.get("effect") == "tide_surge":
                params = bonus.get("effect_params", {})
                if (set(params) != {"window_ticks", "haste_percent", "refund_percent"}
                        or not 20 <= params["window_ticks"] <= 400 or not 10 <= params["haste_percent"] <= 200
                        or not 1 <= params["refund_percent"] <= 100):
                    raise ValueError(f"{path}: set {set_id} tide_surge needs window_ticks, haste_percent and refund_percent")
    return rules


def embermoon_recipes(pack, items, combat):
    recipes = {}
    for boss, rule in pack["bosses"].items():
        if not combat[rule["map"]]["monsters"][boss].get("boss"):
            raise ValueError(f"Invalid hunt target {boss}")

        def offer(item, rank, slot="", previous=""):
            cost = pack["prices"][rank]
            if (item in recipes or item not in items or
                    any(type(cost[k]) is not int or cost[k] <= 0 for k in ("gold", "moon", "marks"))
                    or not 0 <= cost["chance"] <= 100):
                raise ValueError(f"Invalid exchange {item}")
            recipes[item] = dict(cost, boss=boss, seal=rule["seal"], name=rule["name"],
                                 map=rule["map"], slot=slot, previous=previous, rank=rank)

        offer(rule["exclusive"], "exclusive")
        for family in pack["sets"]:
            for slot in rule["slots"]:
                base = "item." + family.removeprefix("set.") + "_" + slot.removesuffix("_1")
                previous = ""
                for rank, suffix in (("base", ""), ("t9", "_t9"), ("t10", "_t10"), ("perfect", "_t10_perfect")):
                    offer(base + suffix, rank, slot, previous)
                    previous = base + suffix
    return recipes


def load_growth_content(schema_dir, item_dir, growth_dir, manifests, asset_dir, maps, combat_server,
                        monsters, affix_dir=None, *, check_assets=True, include_embermoon=True):
    if item_dir is None or growth_dir is None:
        raise ValueError("item and growth sources must be provided together")
    if not combat_server:
        raise ValueError("growth content requires combat content")
    item_schema = Draft202012Validator(read_json(schema_dir / "item.schema.json"))
    growth_schema = Draft202012Validator(read_json(schema_dir / "growth.schema.json"))
    Draft202012Validator.check_schema(item_schema.schema)
    Draft202012Validator.check_schema(growth_schema.schema)
    affixes = load_affix_content(schema_dir, affix_dir)

    # Share item identities across maps for transfers. Only the named maps award hunt loot.
    pack_path = Path(growth_dir) / "embermoon" / "gear.json"
    pack = read_json(pack_path) if include_embermoon and pack_path.exists() else {}
    items = {}
    sources = [(p, read_json(p)) for p in sorted(Path(item_dir).glob("*.json"))]
    sources.extend((pack_path.with_name(item["id"].removeprefix("item.") + ".json"), item)
                   for item in pack.get("items", []))
    for path, record in sources:
        try:
            item_schema.validate(record)
        except ValidationError as exc:
            raise ValueError(f"{path}:{exc.json_path}: {exc.message}") from exc
        if record["id"] != "item." + path.stem:
            raise ValueError(f"{path}: id {record['id']!r} must match file name")
        if record["id"] in items:
            raise ValueError(f"{path}: duplicate item ID {record['id']}")
        kind = record.get("kind", "equipment")
        if kind == "equipment":
            if check_assets:
                resolve_asset(record["asset"], manifests, asset_dir)
            normalized = {
                "schema_version": 1, "id": record["id"], "display_name": record["display_name"],
                "kind": "equipment", "asset": record["asset"], "slot": record["slot"],
                "rarity": record["rarity"], "attack_bonus": record["attack_bonus"],
                "defense_bonus": record.get("defense_bonus", 0),
                "max_hp_bonus": record.get("max_hp_bonus", 0),
                "tier": record.get("tier", 1), "level_req": record.get("level_req", 1),
                "starter": record["starter"],
            }
            if record.get("trade_peer"):
                normalized["trade_peer"] = record["trade_peer"]
            if record.get("set_id"):
                normalized["set_id"] = record["set_id"]
            if record.get("affix_pool"):
                if not affixes:
                    raise ValueError(f"{path}: item affix_pool requires affix sources")
                for affix_id in record["affix_pool"]:
                    if affix_id not in affixes:
                        raise ValueError(f"{path}: unknown affix {affix_id}")
                    affix = affixes[affix_id]
                    if record["slot"] not in affix["slots"]:
                        raise ValueError(f"{path}: affix {affix_id} does not allow slot {record['slot']}")
                    if affix["min_tier"] > normalized["tier"]:
                        raise ValueError(
                            f"{path}: affix {affix_id} unlocks at tier {affix['min_tier']} above item tier {normalized['tier']}")
                normalized["affix_pool"] = list(record["affix_pool"])
            if record.get("fixed_affixes"):
                if not affixes:
                    raise ValueError(f"{path}: item fixed_affixes requires affix sources")
                for affix_id in record["fixed_affixes"]:
                    if affix_id not in affixes:
                        raise ValueError(f"{path}: unknown affix {affix_id}")
                    affix = affixes[affix_id]
                    if record["slot"] not in affix["slots"]:
                        raise ValueError(f"{path}: affix {affix_id} does not allow slot {record['slot']}")
                    if affix["min_tier"] > normalized["tier"]:
                        raise ValueError(
                            f"{path}: affix {affix_id} unlocks at tier {affix['min_tier']} above item tier {normalized['tier']}")
                if "unique_effect" not in record:
                    raise ValueError(f"{path}: fixed_affixes require a unique_effect")
                normalized["fixed_affixes"] = list(record["fixed_affixes"])
            if record.get("unique_effect"):
                if record["unique_effect"]["id"] not in KNOWN_UNIQUE_EFFECTS:
                    raise ValueError(f"{path}: unknown unique effect {record['unique_effect']['id']}")
                if "fixed_affixes" not in record:
                    raise ValueError(f"{path}: unique_effect requires fixed_affixes")
                normalized["unique_effect"] = dict(record["unique_effect"])
            if normalized["starter"] and (normalized["slot"] != "weapon" or normalized["level_req"] != 1):
                raise ValueError(f"{path}: starter item must be a level-1 weapon")
        else:
            for field in EQUIPMENT_ONLY_FIELDS:
                if field in record:
                    raise ValueError(f"{path}: {kind} item must not define {field}")
            normalized = {
                "schema_version": 1, "id": record["id"], "display_name": record["display_name"],
                "kind": kind, "rarity": record["rarity"], "stack_max": record["stack_max"],
            }
            if kind == "material":
                if "use" in record:
                    raise ValueError(f"{path}: material item must not define use")
            else:
                if "use" not in record:
                    raise ValueError(f"{path}: {kind} item must define use")
                normalized["use"] = dict(record["use"])
        items[record["id"]] = normalized
    if not items:
        raise ValueError(f"{item_dir}: no item definitions")
    starters = [item_id for item_id, record in items.items() if record.get("starter")]
    if len(starters) != 1:
        raise ValueError(f"{item_dir}: expected exactly one starter item, got {starters}")

    client_profiles = {}
    server_profiles = {}
    recipes = embermoon_recipes(pack, items, combat_server) if pack else {}
    public_recipes = {key: dict(rule, location=maps[rule["map"]]["display_name"])
                      for key, rule in recipes.items()}
    for map_id, rewards in pack.get("drops", {}).items():
        for monster, changes in rewards.items():
            for key, weight in changes.items():
                if weight and key in public_recipes:
                    public_recipes[key]["source"] = (maps[map_id]["display_name"] + " · "
                                                      + monsters[monster]["display_name"])
    for key, rule in public_recipes.items():
        if rule["rank"] == "base" and "source" not in rule:
            raise ValueError(f"Missing natural drop for {key}")
    for path in sorted(Path(growth_dir).glob("*.json")):
        record = read_json(path)
        if pack:
            record["sets"].update(pack["sets"])
            for boss in pack["bosses"].values():
                record["currencies"].append(dict(id=boss["seal"], display_name=boss["name"] + "印记", icon="coin_moon"))
            for mid, changes in pack["drops"].get(record["map"], {}).items():
                reward = record["monsters"][mid]
                weights = {d["item"]: d["weight"] for d in reward["drops"]}
                weights.update(changes)
                reward["drops"] = [dict(item=i, weight=w) for i, w in weights.items() if w]
        try:
            growth_schema.validate(record)
        except ValidationError as exc:
            raise ValueError(f"{path}:{exc.json_path}: {exc.message}") from exc
        if record["id"] != "growth." + path.stem:
            raise ValueError(f"{path}: id {record['id']!r} must match file name")
        map_id = record["map"]
        if map_id not in maps:
            raise ValueError(f"{path}: unknown map {map_id}")
        if map_id not in combat_server:
            raise ValueError(f"{path}: map {map_id} has no combat profile")
        if map_id in server_profiles:
            raise ValueError(f"{path}: duplicate growth profile for {map_id}")
        player = record["player"]
        if len(player["xp_to_next"]) != player["max_level"] - 1:
            raise ValueError(f"{path}: player.xp_to_next must contain max_level - 1 entries")
        if player["ownership_ticks"] > player["drop_lifetime_ticks"]:
            raise ValueError(f"{path}: player.ownership_ticks must not exceed drop_lifetime_ticks")
        rules = validate_inventory_rules(path, record, items, player["bag_capacity"])
        starter = player["starter_item"]
        if starter not in items:
            raise ValueError(f"{path}: unknown starter item {starter}")
        if not items[starter].get("starter"):
            raise ValueError(f"{path}: starter item {starter} is not marked starter")
        if record["first_drop"] not in items:
            raise ValueError(f"{path}: unknown first_drop {record['first_drop']}")
        if record["first_drop"] == starter:
            raise ValueError(f"{path}: first_drop must not be the starter item")
        affix_counts = dict(DEFAULT_AFFIX_COUNTS)
        affix_counts.update(record.get("affix_counts", {}))
        if affix_counts["common"] > affix_counts["rare"] or affix_counts["rare"] > affix_counts["epic"]:
            raise ValueError(f"{path}: affix_counts must be non-decreasing by rarity")
        for item_id, item in items.items():
            if item.get("kind") != "equipment":
                continue
            if item.get("fixed_affixes"):
                fixed = item["fixed_affixes"]
                if len({affixes[affix_id]["stat"] for affix_id in fixed}) != len(fixed):
                    raise ValueError(f"{path}: item {item_id} fixed_affixes repeat a stat")
                continue
            pool = item.get("affix_pool", [])
            if not pool:
                if affix_counts[item["rarity"]] > 0:
                    raise ValueError(f"{path}: item {item_id} has no affix_pool for rarity {item['rarity']}")
                continue
            eligible = [affixes[affix_id] for affix_id in pool if affixes[affix_id]["min_tier"] <= item["tier"]]
            stats = {affix["stat"] for affix in eligible}
            if len(stats) < affix_counts[item["rarity"]]:
                raise ValueError(
                    f"{path}: item {item_id} affix_pool has {len(stats)} distinct stats, needs {affix_counts[item['rarity']]}")

        supply_kit = list(player.get("supply_kit", []))
        if len(supply_kit) > 32:
            raise ValueError(f"{path}: supply_kit is too long")
        if supply_kit_slots(items, supply_kit) > player["bag_capacity"]:
            raise ValueError(f"{path}: supply_kit does not fit the starting bag")
        for kit_item in supply_kit:
            if kit_item not in items:
                raise ValueError(f"{path}: supply_kit references unknown item {kit_item}")
            if items[kit_item].get("level_req", 1) > player["max_level"]:
                raise ValueError(f"{path}: supply_kit item {kit_item} exceeds max level")
        combat = combat_server[map_id]
        if combat["player"]["max_hp"] != player["base_max_hp"]:
            raise ValueError(f"{path}: player.base_max_hp must match combat player max_hp")
        if combat["player"]["attack_damage"] != player["base_attack"]:
            raise ValueError(f"{path}: player.base_attack must match combat player attack_damage")
        combat_monsters = set(combat["monsters"])
        reward_monsters = set(record["monsters"])
        if reward_monsters != combat_monsters:
            raise ValueError(
                f"{path}: monsters {sorted(reward_monsters)} must match combat monsters {sorted(combat_monsters)}")
        used_items = {starter, record["first_drop"], *supply_kit}
        for monster_id, reward in record["monsters"].items():
            if monster_id not in monsters:
                raise ValueError(f"{path}: unknown monster {monster_id}")
            seen_drops = set()
            total_weight = 0
            for drop in reward["drops"]:
                if drop["item"] not in items:
                    raise ValueError(f"{path}: {monster_id} drops unknown item {drop['item']}")
                if drop["item"] in seen_drops:
                    raise ValueError(f"{path}: {monster_id} repeats drop item {drop['item']}")
                if items[drop["item"]].get("level_req", 1) > player["max_level"]:
                    raise ValueError(f"{path}: {monster_id} drops {drop['item']} above profile max level")
                seen_drops.add(drop["item"])
                total_weight += drop["weight"]
                used_items.add(drop["item"])
            if total_weight > 100:
                raise ValueError(f"{path}: {monster_id} drop weights total {total_weight}, above 100")

        client_items = {}
        for item_id in sorted(items):
            item = items[item_id]
            entry = {
                "display_name": item["display_name"], "kind": item["kind"], "rarity": item["rarity"],
            }
            if item["kind"] == "equipment":
                entry.update({
                    "asset": item["asset"], "slot": item["slot"],
                    "attack_bonus": item["attack_bonus"], "defense_bonus": item["defense_bonus"],
                    "max_hp_bonus": item["max_hp_bonus"], "tier": item["tier"],
                    "level_req": item["level_req"], "starter": item["starter"],
                })
                if item.get("affix_pool"):
                    entry["affix_pool"] = list(item["affix_pool"])
                if item.get("fixed_affixes"):
                    entry["fixed_affixes"] = list(item["fixed_affixes"])
                if item.get("unique_effect"):
                    entry["unique_effect"] = dict(item["unique_effect"])
                if item.get("set_id"):
                    entry["set_id"] = item["set_id"]
            else:
                entry["stack_max"] = item["stack_max"]
                if item.get("use"):
                    entry["use"] = dict(item["use"])
            client_items[item_id] = entry
        client_affixes = {
            affix_id: {
                "display_name": affix["display_name"], "stat": affix["stat"],
                "min": affix["min"], "max": affix["max"], "slots": list(affix["slots"]),
            }
            for affix_id, affix in sorted(affixes.items())
        }
        client_profiles[map_id] = {
            "id": record["id"],
            "pickup_range_m": player["pickup_range_m"],
            "bag_capacity": player["bag_capacity"],
            "slots": [dict(slot) for slot in EQUIPMENT_SLOTS],
            "affix_counts": affix_counts,
            "affixes": client_affixes,
            "items": client_items,
            "currencies": [dict(entry) for entry in rules["currencies"]],
            "bag_expand": dict(rules["bag_expand"]),
            "salvage": dict(rules["salvage"]),
            "enhance": dict(rules["enhance"]),
            "sets": dict(rules["sets"]),
        }
        server_profiles[map_id] = {
            "id": record["id"],
            "map": map_id,
            "player": player,
            "first_drop": record["first_drop"],
            "slots": [dict(slot) for slot in EQUIPMENT_SLOTS],
            "affix_counts": affix_counts,
            "affixes": {affix_id: dict(affix) for affix_id, affix in sorted(affixes.items())},
            "items": {item_id: items[item_id] for item_id in sorted(items)},
            "monsters": record["monsters"],
            "currencies": [dict(entry) for entry in rules["currencies"]],
            "bag_expand": dict(rules["bag_expand"]),
            "salvage": dict(rules["salvage"]),
            "enhance": dict(rules["enhance"]),
            "affix_growth": {curve: list(values) for curve, values in rules["affix_growth"].items()},
            "sets": dict(rules["sets"]),
        }
        if recipes:
            client_profiles[map_id]["exchanges"] = public_recipes
            # The server embeds the public display names in hunt snapshots so the
            # client contract can validate and show where each target comes from.
            server_profiles[map_id]["exchanges"] = public_recipes
    if not server_profiles:
        raise ValueError(f"{growth_dir}: no growth profiles")
    return client_profiles, server_profiles


def load_npc_quest_content(schema_dir, npc_dir, quest_dir, manifests, asset_dir, maps,
                           combat_server, monsters, *, check_assets=True):
    if npc_dir is None or quest_dir is None:
        raise ValueError("npc and quest sources must be provided together")
    npc_schema = Draft202012Validator(read_json(schema_dir / "npc.schema.json"))
    quest_schema = Draft202012Validator(read_json(schema_dir / "quest.schema.json"))
    Draft202012Validator.check_schema(npc_schema.schema)
    Draft202012Validator.check_schema(quest_schema.schema)

    npcs = {}
    for path in sorted(Path(npc_dir).glob("*.json")):
        record = read_json(path)
        try:
            npc_schema.validate(record)
        except ValidationError as exc:
            raise ValueError(f"{path}:{exc.json_path}: {exc.message}") from exc
        if record["id"] != "npc." + path.stem:
            raise ValueError(f"{path}: id {record['id']!r} must match file name")
        if record["id"] in npcs:
            raise ValueError(f"{path}: duplicate NPC ID {record['id']}")
        map_id = record["map"]
        if map_id not in maps:
            raise ValueError(f"{path}: unknown map {map_id}")
        source_map = maps[map_id]
        layout = source_map.get("layout")
        if not layout:
            raise ValueError(f"{path}: map {map_id} has no layout")
        if check_assets:
            resolve_asset(record["asset"], manifests, asset_dir)
        x, z = record["position_xz"]
        if not in_bounds(source_map, x, z):
            raise ValueError(f"{path}: NPC position lies outside bounds")
        fx, fz = record["facing_xz"]
        if math.hypot(fx, fz) <= 0.1:
            raise ValueError(f"{path}: NPC facing vector must be non-zero")
        radius = layout["character_radius_m"]
        if not walkable_clear(layout, x, z, radius):
            raise ValueError(f"{path}: NPC must stand on clear walkable ground")
        if any(blocker_distance(x, z, blocker) <= radius + 0.1 for blocker in layout["blockers"]):
            raise ValueError(f"{path}: NPC overlaps a map blocker")
        if not point_in_polygon(x, z, layout["safe_zone"]["polygon_xz"]):
            raise ValueError(f"{path}: NPC must stand inside the camp safe zone")
        npcs[record["id"]] = record
    if not npcs:
        raise ValueError(f"{npc_dir}: no NPC definitions")

    quests = {}
    for path in sorted(Path(quest_dir).glob("*.json")):
        record = read_json(path)
        try:
            quest_schema.validate(record)
        except ValidationError as exc:
            raise ValueError(f"{path}:{exc.json_path}: {exc.message}") from exc
        if record["id"] != "quest." + path.stem:
            raise ValueError(f"{path}: id {record['id']!r} must match file name")
        if record["id"] in quests:
            raise ValueError(f"{path}: duplicate quest ID {record['id']}")
        map_id = record["map"]
        if map_id not in maps:
            raise ValueError(f"{path}: unknown map {map_id}")
        if map_id not in combat_server:
            raise ValueError(f"{path}: map {map_id} has no combat profile")
        giver = record["giver_npc"]
        if giver not in npcs:
            raise ValueError(f"{path}: unknown giver NPC {giver}")
        if npcs[giver]["map"] != map_id:
            raise ValueError(f"{path}: giver NPC {giver} is on another map")
        for objective in record["objectives"]:
            known_elsewhere = any(
                objective["monster"] in profile["monsters"] for profile in combat_server.values()
            )
            if objective["monster"] not in monsters or not known_elsewhere:
                raise ValueError(f"{path}: objective references unknown monster or unplaced monster {objective['monster']}")
        quests[record["id"]] = record
    if not quests:
        raise ValueError(f"{quest_dir}: no quest definitions")

    referenced = set()
    for npc in npcs.values():
        for quest_id in npc["quests"]:
            if quest_id not in quests:
                raise ValueError(f"{npc['id']}: references unknown quest {quest_id}")
            quest = quests[quest_id]
            if quest["giver_npc"] != npc["id"]:
                raise ValueError(f"{npc['id']}: quest {quest_id} names giver {quest['giver_npc']}")
            if quest["map"] != npc["map"]:
                raise ValueError(f"{npc['id']}: quest {quest_id} is on another map")
            if quest_id in referenced:
                raise ValueError(f"{quest_id}: referenced by more than one NPC slot")
            referenced.add(quest_id)
    for quest_id, quest in quests.items():
        if quest_id not in referenced:
            raise ValueError(f"quest {quest_id}: giver {quest['giver_npc']} does not list it in quests")

    npc_client = {}
    npc_server = {}
    for map_id in sorted(maps):
        map_npcs = [npcs[npc_id] for npc_id in sorted(npcs) if npcs[npc_id]["map"] == map_id]
        if not map_npcs:
            continue
        npc_client[map_id] = [
            {
                "id": record["id"], "display_name": record["display_name"], "title": record["title"],
                "map": record["map"], "asset": record["asset"], "position_xz": record["position_xz"],
                "facing_xz": record["facing_xz"], "interaction_radius_m": record["interaction_radius_m"],
                "quests": record["quests"],
                **({"service": record["service"]} if "service" in record else {}),
            }
            for record in map_npcs
        ]
        npc_server[map_id] = [
            {
                "id": record["id"], "map": record["map"], "position_xz": record["position_xz"],
                "facing_xz": record["facing_xz"], "interaction_radius_m": record["interaction_radius_m"],
                "quests": record["quests"],
                **({"service": record["service"]} if "service" in record else {}),
            }
            for record in map_npcs
        ]
    quest_client = {}
    quest_server = {}
    for map_id in sorted(maps):
        ordered = []
        for npc_id in sorted(npcs):
            npc = npcs[npc_id]
            if npc["map"] == map_id:
                ordered.extend(quests[quest_id] for quest_id in npc["quests"])
        if not ordered:
            continue
        quest_client[map_id] = [
            {
                "id": record["id"], "map": record["map"], "giver_npc": record["giver_npc"],
                "title": record["title"], "summary": record["summary"],
                "objectives": record["objectives"], "reward": record["reward"],
                "dialogue": record["dialogue"],
            }
            for record in ordered
        ]
        quest_server[map_id] = [
            {
                "id": record["id"], "map": record["map"], "giver_npc": record["giver_npc"],
                "objectives": record["objectives"], "reward": record["reward"],
            }
            for record in ordered
        ]
    return npc_client, quest_client, npc_server, quest_server


def load_portal_content(schema_dir, portal_dir, source_records):
    schema = Draft202012Validator(read_json(schema_dir / "portal.schema.json"))
    Draft202012Validator.check_schema(schema.schema)
    portals = {}
    for path in sorted(Path(portal_dir).glob("*.json")):
        record = read_json(path)
        try:
            schema.validate(record)
        except ValidationError as exc:
            raise ValueError(f"{path}:{exc.json_path}: {exc.message}") from exc
        if record["id"] != "portal." + path.stem:
            raise ValueError(f"{path}: id {record['id']!r} must match file name")
        if record["id"] in portals:
            raise ValueError(f"{path}: duplicate portal ID {record['id']}")
        map_id = record["map"]
        source_map = source_records.get(map_id)
        if source_map is None or "layout" not in source_map:
            raise ValueError(f"{path}: unknown map {map_id}")
        layout = source_map["layout"]
        x, z = record["position_xz"]
        if not in_bounds(source_map, x, z):
            raise ValueError(f"{path}: portal position lies outside bounds")
        if not walkable_contains(layout, x, z, 0.05):
            raise ValueError(f"{path}: portal position is not on walkable ground")
        inside = point_in_polygon(x, z, layout["safe_zone"]["polygon_xz"])
        if source_map["id"] == "map.embermoon_city" and inside:
            raise ValueError(f"{path}: sanctuary exits must be outside the safe zone")
        if layout.get("kind", "legacy") in ("legacy", "city") and source_map["id"] != "map.embermoon_city" and not inside:
            raise ValueError(f"{path}: portal must sit inside the safe zone")
        for blocker in layout["blockers"]:
            if blocker_distance(x, z, blocker) <= layout["character_radius_m"] + 0.2:
                raise ValueError(f"{path}: portal overlaps {blocker['id']}")
        target_id = record["target_map"]
        target_map = source_records.get(target_id)
        if target_map is None or "layout" not in target_map:
            raise ValueError(f"{path}: portal references unknown target map {target_id}")
        target_layout = target_map["layout"]
        tx, tz = record["target_spawn_xz"]
        if not in_bounds(target_map, tx, tz):
            raise ValueError(f"{path}: portal target spawn lies outside {target_id}")
        if not walkable_contains(target_layout, tx, tz, 0.05):
            raise ValueError(f"{path}: portal target spawn is not walkable on {target_id}")
        if not point_in_polygon(tx, tz, target_layout["safe_zone"]["polygon_xz"]):
            raise ValueError(f"{path}: portal target spawn must sit inside {target_id} safe zone")
        for blocker in target_layout["blockers"]:
            if blocker_distance(tx, tz, blocker) <= target_layout["character_radius_m"] + 0.2:
                raise ValueError(f"{path}: portal target spawn overlaps {blocker['id']}")
        portals[record["id"]] = record
    if not portals:
        raise ValueError(f"{portal_dir}: no portal definitions")
    portals_client = {}
    portals_server = {}
    for map_id in sorted(source_records):
        for portal_id in sorted(portals):
            record = portals[portal_id]
            if record["map"] != map_id:
                continue
            portals_client.setdefault(map_id, []).append({
                "id": portal_id, "display_name": record["display_name"],
                "position_xz": record["position_xz"], "radius_m": record["radius_m"],
            })
            portals_server.setdefault(map_id, []).append({
                "id": portal_id, "map": map_id, "position_xz": record["position_xz"],
                "radius_m": record["radius_m"], "target_map": record["target_map"],
                "target_spawn_xz": record["target_spawn_xz"], "min_level": record["min_level"],
            })
    return portals_client, portals_server


def load_event_content(schema_dir, event_dir):
    if event_dir is None:
        return {}
    schema = Draft202012Validator(read_json(schema_dir / "event.schema.json"))
    Draft202012Validator.check_schema(schema.schema)
    events = {}
    for path in sorted(Path(event_dir).glob("*.json")):
        record = read_json(path)
        try:
            schema.validate(record)
        except ValidationError as exc:
            raise ValueError(f"{path}:{exc.json_path}: {exc.message}") from exc
        if record["id"] != "event." + path.stem:
            raise ValueError(f"{path}: id {record['id']!r} must match file name")
        if record["id"] in events:
            raise ValueError(f"{path}: duplicate event ID {record['id']}")
        if record["effect"]["kind"] != "xp_bonus":
            raise ValueError(f"{path}: unsupported event effect {record['effect']['kind']!r}")
        events[record["id"]] = record
    if not events:
        raise ValueError(f"{event_dir}: no event definitions")
    client = {}
    server = {}
    for event_id in sorted(events):
        record = events[event_id]
        client[event_id] = {
            "display_name": record["display_name"],
            "summary": record["summary"],
            "xp_bonus_percent": record["effect"]["percent"],
        }
        server[event_id] = {
            "id": record["id"],
            "display_name": record["display_name"],
            "summary": record["summary"],
            "duration_seconds": record["duration_seconds"],
            "xp_bonus_percent": record["effect"]["percent"],
        }
    return client, server


CHARACTER_STAT_KEYS = (
    "max_hp", "max_mp", "attack", "defense", "defense_reduction",
    "crit_rate", "crit_damage", "attack_speed", "damage_bonus", "break_power",
    "damage_reduction", "effective_hp", "poise", "life_steal", "mana_regen",
    "cooldown_reduction", "move_speed",
    "fire_damage", "frost_damage", "shadow_damage",
    "fire_resist", "frost_resist", "shadow_resist",
    "moonlight_max", "moonlight_gain", "moonlight_power",
)
CHARACTER_GROUPS = ("base", "offense", "defense", "tempo", "elements", "moonlight")
CHARACTER_DERIVED_STATS = {"defense_reduction": "base", "effective_hp": "defense"}


def _validate_skill_costs(skill_id, record, additive_keys):
    kind = record["kind"]
    max_level = record.get("max_level", 1)
    costs = record.get("upgrade_costs", [])
    if max_level == 1 and costs:
        raise ValueError(f"{skill_id}: max_level 1 must not define upgrade_costs")
    if max_level > 1 and len(costs) != max_level - 1:
        raise ValueError(f"{skill_id}: upgrade_costs must contain {max_level - 1} entries")
    for index, cost in enumerate(costs):
        if cost["points"] <= 0 and cost["gold"] <= 0:
            raise ValueError(f"{skill_id}: upgrade_costs[{index}] must cost points or gold")
    learn = record.get("learn_cost", {"points": 0, "gold": 0})
    if max_level > 1 and kind == "active" and learn["points"] <= 0 and learn["gold"] <= 0:
        raise ValueError(f"{skill_id}: learn_cost must cost points or gold")
    if kind == "passive":
        bonus = record.get("passive_bonus") or {}
        proc = record.get("proc")
        if not bonus and not proc:
            raise ValueError(f"{skill_id}: passive skill needs passive_bonus or proc")
        for key in bonus:
            if key not in additive_keys:
                raise ValueError(f"{skill_id}: passive_bonus has unknown stat {key}")
        if "effect" in record and record["effect"] != "damage":
            raise ValueError(f"{skill_id}: passive skill cannot use effect {record['effect']}")
        if proc and proc.get("trigger") != "basic_attack":
            raise ValueError(f"{skill_id}: passive proc must trigger on basic_attack")
        if proc and record.get("element") and proc.get("element") and record["element"] != proc["element"]:
            raise ValueError(f"{skill_id}: passive proc element must match skill element")
    else:
        effect = record.get("effect", "damage")
        shape = record.get("shape", "cone")
        if effect == "damage":
            if "damage_percent" not in record:
                raise ValueError(f"{skill_id}: damage skill needs damage_percent")
            if shape == "line":
                if "line_width_m" not in record:
                    raise ValueError(f"{skill_id}: line skill needs line_width_m")
            elif shape == "cone":
                if "half_angle_deg" not in record:
                    raise ValueError(f"{skill_id}: cone skill needs half_angle_deg")
            else:
                raise ValueError(f"{skill_id}: unknown damage shape {shape}")
        elif effect == "buff":
            if not record.get("self_buff"):
                raise ValueError(f"{skill_id}: buff skill needs self_buff")
        elif effect == "imbue":
            if not record.get("self_buff"):
                raise ValueError(f"{skill_id}: imbue skill needs self_buff")
            if "imbue_bonus_percent" not in record or "imbue_radius_m" not in record:
                raise ValueError(f"{skill_id}: imbue skill needs imbue_bonus_percent and imbue_radius_m")
        elif effect == "dash":
            if shape != "dash":
                raise ValueError(f"{skill_id}: dash skill must use shape dash")
            if "dash_distance_m" not in record or "dash_hit_radius_m" not in record:
                raise ValueError(f"{skill_id}: dash skill needs dash_distance_m and dash_hit_radius_m")
            if "damage_percent" not in record:
                raise ValueError(f"{skill_id}: dash skill needs damage_percent")
        elif effect == "toggle":
            if not record.get("self_buff"):
                raise ValueError(f"{skill_id}: toggle skill needs self_buff")
        else:
            raise ValueError(f"{skill_id}: unknown effect {effect}")
        if ("far_bonus_percent" in record) != ("far_distance_m" in record):
            raise ValueError(f"{skill_id}: far_bonus_percent and far_distance_m must appear together")
        if ("execute_threshold_percent" in record) != ("execute_bonus_percent" in record):
            raise ValueError(f"{skill_id}: execute fields must appear together")
        if record.get("target_buff") and effect not in ("damage", "dash"):
            raise ValueError(f"{skill_id}: target_buff is only valid for damage or dash skills")


def load_character_content(schema_dir, character_dir, skills, quests):
    if character_dir is None:
        return None, None
    if not skills:
        raise ValueError("character content requires skill sources")
    char_schema = Draft202012Validator(read_json(Path(schema_dir) / "character.schema.json"))
    Draft202012Validator.check_schema(char_schema.schema)
    directory = Path(character_dir)
    paths = sorted(directory.glob("*.json"))
    if len(paths) != 1 or paths[0].stem != "core":
        raise ValueError(f"{character_dir}: expected exactly one core.json character source")
    record = read_json(paths[0])
    path = paths[0]
    try:
        char_schema.validate(record)
    except ValidationError as exc:
        raise ValueError(f"{path}:{exc.json_path}: {exc.message}") from exc
    if record["id"] != "character.core":
        raise ValueError(f"{path}: id must be character.core")

    group_keys = [group["key"] for group in record["groups"]]
    if len(set(group_keys)) != len(group_keys) or set(group_keys) != set(CHARACTER_GROUPS):
        raise ValueError(f"{path}: groups must define each of {CHARACTER_GROUPS} once")
    stat_keys = [entry["key"] for entry in record["stats"]]
    if len(set(stat_keys)) != len(stat_keys) or set(stat_keys) != set(CHARACTER_STAT_KEYS):
        missing = sorted(set(CHARACTER_STAT_KEYS) - set(stat_keys))
        unknown = sorted(set(stat_keys) - set(CHARACTER_STAT_KEYS))
        raise ValueError(f"{path}: stats catalog mismatch missing={missing} unknown={unknown}")
    for entry in record["stats"]:
        derived_group = CHARACTER_DERIVED_STATS.get(entry["key"])
        is_derived = derived_group is not None
        if bool(entry.get("derived", False)) != is_derived:
            raise ValueError(f"{path}: only {sorted(CHARACTER_DERIVED_STATS)} may be marked derived")
        if is_derived and entry["group"] != derived_group:
            raise ValueError(f"{path}: {entry['key']} must stay in the {derived_group} group")
        if entry["group"] not in group_keys:
            raise ValueError(f"{path}: stat {entry['key']} has unknown group {entry['group']}")
    additive_keys = {entry["key"] for entry in record["stats"] if not entry.get("derived", False)}
    # 元属性（经验加成等）可被天赋/被动引用，但不进入战斗属性面板目录。
    additive_keys |= {"xp_bonus"}

    buffs = record["buffs"]
    for buff_id, buff in buffs.items():
        sign = 1 if buff["kind"] == "buff" else -1
        for key, value in buff["effects"].items():
            if key not in additive_keys:
                raise ValueError(f"{path}: buff {buff_id} alters unknown or derived stat {key}")
            if value == 0:
                raise ValueError(f"{path}: buff {buff_id} has a zero effect on {key}")
            if buff["kind"] == "debuff" and value > 0:
                raise ValueError(f"{path}: debuff {buff_id} must not grant positive {key}")
        if "control" in buff:
            if buff["control"] != "stun":
                raise ValueError(f"{path}: buff {buff_id} has unknown control {buff['control']}")
            if buff["kind"] != "debuff":
                raise ValueError(f"{path}: buff {buff_id} control requires a debuff")

    imbue_buffs = {}
    for skill_id, skill in sorted(skills.items()):
        _validate_skill_costs(skill_id, skill, additive_keys)
        buff_id = skill.get("self_buff")
        if buff_id and buff_id not in buffs:
            raise ValueError(f"{skill_id}: references unknown buff {buff_id}")
        target_buff = skill.get("target_buff")
        if target_buff:
            if target_buff not in buffs:
                raise ValueError(f"{skill_id}: references unknown buff {target_buff}")
            if buffs[target_buff]["kind"] != "debuff":
                raise ValueError(f"{skill_id}: target_buff {target_buff} must be a debuff")
        if skill.get("effect") == "imbue":
            if buff_id in imbue_buffs:
                raise ValueError(f"{skill_id}: imbue buff {buff_id} is already used by {imbue_buffs[buff_id]}")
            imbue_buffs[buff_id] = skill_id
        if skill.get("effect") == "toggle":
            toggle_buff = buffs.get(buff_id or "")
            if toggle_buff and toggle_buff["kind"] != "buff":
                raise ValueError(f"{skill_id}: toggle skill must reference a buff")
    starting_skill = record["rules"]["starting_skill"]
    if starting_skill not in skills:
        raise ValueError(f"{path}: starting_skill {starting_skill} is not defined")
    if skills[starting_skill]["kind"] != "active":
        raise ValueError(f"{path}: starting_skill {starting_skill} must be active")
    if skills[starting_skill].get("max_level", 1) < 1:
        raise ValueError(f"{path}: starting_skill {starting_skill} is invalid")

    titles = record["titles"]
    title_ids = [title["id"] for title in titles]
    if len(set(title_ids)) != len(title_ids):
        raise ValueError(f"{path}: duplicate title id")
    title_by_id = {title["id"]: title for title in titles}
    if record["rules"]["starting_title"] not in title_by_id:
        raise ValueError(f"{path}: starting_title is not defined")
    starter_title = title_by_id[record["rules"]["starting_title"]]
    cond = starter_title["condition"]
    if not (cond["kind"] == "always" or (cond["kind"] == "level" and cond.get("level", 99) <= 1)):
        raise ValueError(f"{path}: starting_title must be unlocked at level 1")
    quest_ids = set(quests.keys()) if quests else set()
    for title in titles:
        condition = title["condition"]
        if condition["kind"] == "quest" and condition["quest"] not in quest_ids:
            raise ValueError(f"{path}: title {title['id']} references unknown quest {condition['quest']}")

    talent_defs = record["talents"]
    branch_ids = [branch["id"] for branch in talent_defs["branches"]]
    if len(set(branch_ids)) != len(branch_ids):
        raise ValueError(f"{path}: duplicate talent branch id")
    node_ids = [node["id"] for node in talent_defs["nodes"]]
    if len(set(node_ids)) != len(node_ids):
        raise ValueError(f"{path}: duplicate talent node id")
    nodes_by_id = {node["id"]: node for node in talent_defs["nodes"]}
    for branch_id in branch_ids:
        if not any(node["branch"] == branch_id for node in talent_defs["nodes"]):
            raise ValueError(f"{path}: talent branch {branch_id} has no nodes")
    for node in talent_defs["nodes"]:
        if node["branch"] not in branch_ids:
            raise ValueError(f"{path}: talent {node['id']} references unknown branch {node['branch']}")
        for key in node["bonuses"]:
            if key not in additive_keys:
                raise ValueError(f"{path}: talent {node['id']} alters unknown or derived stat {key}")
        for prereq in node["requires"]:
            if prereq not in nodes_by_id or prereq == node["id"]:
                raise ValueError(f"{path}: talent {node['id']} has invalid prerequisite {prereq}")
            if nodes_by_id[prereq]["tier"] >= node["tier"]:
                raise ValueError(f"{path}: talent {node['id']} prerequisite {prereq} must be in an earlier tier")
        if node["tier"] == 1 and node["requires"]:
            raise ValueError(f"{path}: tier 1 talent {node['id']} must not require other talents")
    for guild_id, guild in record["guilds"].items():
        for key in guild["bonuses"]:
            if key not in additive_keys:
                raise ValueError(f"{path}: guild {guild_id} alters unknown or derived stat {key}")

    def skill_public(skill_id, skill):
        entry = {
            "id": skill_id, "display_name": skill["display_name"], "description": skill["description"],
            "kind": skill["kind"], "icon": skill.get("icon", skill_id.split(".", 1)[1]),
            "element": skill.get("element", "physical"),
            "level_req": skill.get("level_req", 1), "max_level": skill.get("max_level", 1),
            "mana_cost": skill.get("mana_cost", 0),
            "learn_cost": dict(skill.get("learn_cost", {"points": 0, "gold": 0})),
            "upgrade_costs": [dict(cost) for cost in skill.get("upgrade_costs", [])],
        }
        if skill["kind"] == "passive":
            if skill.get("passive_bonus"):
                entry["passive_bonus"] = dict(skill.get("passive_bonus", {}))
            if skill.get("proc"):
                entry["proc"] = dict(skill["proc"])
            if skill.get("break_value"):
                entry["break_value"] = skill["break_value"]
        else:
            effect = skill.get("effect", "damage")
            entry["effect"] = effect
            for key in ("shape", "range_m", "half_angle_deg", "line_width_m", "min_range_m",
                        "cast_ticks", "impact_ticks", "cooldown_ticks", "damage_percent",
                        "damage_per_level", "armor_pen_percent", "far_bonus_percent", "far_distance_m",
                        "execute_threshold_percent", "execute_bonus_percent", "dash_distance_m",
                        "dash_hit_radius_m", "imbue_bonus_percent", "imbue_bonus_per_level",
                        "imbue_radius_m", "imbue_splash_percent", "self_buff", "target_buff",
                        "break_value"):
                if key in skill:
                    entry[key] = skill[key]
        return entry

    client_skills = {skill_id: skill_public(skill_id, skill) for skill_id, skill in sorted(skills.items())}
    server_skills = {skill_id: dict(entry) for skill_id, entry in client_skills.items()}
    client_character = {
        "id": record["id"],
        "rules": dict(record["rules"]),
        "groups": [dict(group) for group in record["groups"]],
        "stats": [dict(entry) for entry in record["stats"]],
        "skills": client_skills,
        "buffs": {buff_id: dict(buff) for buff_id, buff in sorted(buffs.items())},
        "titles": [dict(title) for title in titles],
        "talents": {
            "branches": [dict(branch) for branch in talent_defs["branches"]],
            "nodes": [dict(node) for node in talent_defs["nodes"]],
        },
        "guilds": {guild_id: dict(guild) for guild_id, guild in sorted(record["guilds"].items())},
        "artifacts": {artifact_id: dict(artifact)
                      for artifact_id, artifact in sorted(record["artifacts"].items())},
    }
    server_character = {
        "id": record["id"],
        "rules": dict(record["rules"]),
        "skills": server_skills,
        "buffs": {buff_id: {
            "kind": buff["kind"], "duration_ticks": buff["duration_ticks"],
            "effects": dict(buff["effects"]),
            **({"control": buff["control"]} if buff.get("control") else {}),
        } for buff_id, buff in sorted(buffs.items())},
        "titles": {title["id"]: {"display_name": title["display_name"], "condition": dict(title["condition"])}
                   for title in titles},
        "talents": {
            "branches": list(branch_ids),
            "nodes": {node["id"]: {
                "branch": node["branch"], "tier": node["tier"],
                "display_name": node["display_name"], "max_rank": node["max_rank"],
                "requires": list(node["requires"]), "level_req": node["level_req"],
                "bonuses": dict(node["bonuses"]),
            } for node in talent_defs["nodes"]},
        },
        "guilds": {guild_id: {"display_name": guild["display_name"], "bonuses": dict(guild["bonuses"])}
                   for guild_id, guild in sorted(record["guilds"].items())},
        "artifacts": {artifact_id: {
            "display_name": artifact["display_name"], "effect": artifact["effect"],
            "unlock_level": artifact["unlock_level"], "cooldown_ticks": artifact["cooldown_ticks"],
        } for artifact_id, artifact in sorted(record["artifacts"].items())},
    }
    return client_character, server_character


LANDMARK_KIND_LABELS = {
    "altar": "祭坛", "anvil": "铁砧", "banner": "战旗", "bone_pile": "骸骨堆",
    "crypt": "地宫", "crystal": "晶簇", "fountain": "月泉", "furnace": "熔炉",
    "gate": "界门", "hearth": "炉火", "ice_spire": "冰柱", "keep": "主堡",
    "lava_vent": "熔岩裂口", "market": "集市", "mausoleum": "陵寝", "moongate": "月门",
    "obelisk": "方尖碑", "orchard": "果园", "portal_court": "传送庭", "shipwreck": "沉船",
    "shrine": "神龛", "signpost": "路牌", "terrace": "露台", "tree_giant": "巨树",
    "watchtower": "哨塔", "giant_ribs": "巨骸龙骨", "chasm": "深渊裂口",
    "chasm_ruin": "断桥遗骸", "sanctum": "巨骸圣所",
    "moon_dial": "星盘", "moon_altar": "月台", "star_chapel": "圣龛",
    "star_dial": "星轨", "armillary": "天球仪", "moon_phases": "月相轮盘",
    "eclipse_throne": "王座",
    "mine_derrick": "矿井架", "cauldron_crane": "悬锅吊架", "wheel_core": "轮心熔炉",
    "forge_station": "锻台", "tyrant_anvil": "暴君铁砧", "forge_emblem": "熔脊地徽",
    "forge_shrine": "炉龛",
}


def poi_suffix(value, prefix):
    return value[len(prefix):] if value.startswith(prefix) else value.replace(".", "_")


def load_atlas_content(schema_dir, atlas_dir, source_records, client_maps, npc_client, portals_client,
                       portals_server, combat_client, growth_client):
    """Validate the world atlas/travel source and build client/server projections."""
    path = Path(atlas_dir)
    if path.is_dir():
        files = sorted(path.glob("*.json"))
        if len(files) != 1:
            raise ValueError(f"{path}: atlas directory needs exactly one atlas.json")
        path = files[0]
    schema = read_json(Path(schema_dir) / "atlas.schema.json")
    Draft202012Validator.check_schema(schema)
    try:
        Draft202012Validator(schema).validate(read_json(path))
    except ValidationError as exc:
        raise ValueError(f"{path}:{exc.json_path}: {exc.message}") from exc
    atlas = read_json(path)

    if set(atlas["maps"]) != set(client_maps):
        missing = sorted(set(client_maps) - set(atlas["maps"]))
        extra = sorted(set(atlas["maps"]) - set(client_maps))
        raise ValueError(f"{path}: atlas map coverage mismatch missing={missing} extra={extra}")

    world = atlas["world"]
    continent_ids = [continent["id"] for continent in world["continents"]]
    if len(set(continent_ids)) != len(continent_ids):
        raise ValueError(f"{path}: duplicate continent id")
    for link in world["links"]:
        if link["from"] not in continent_ids or link["to"] not in continent_ids or link["from"] == link["to"]:
            raise ValueError(f"{path}: continent link {link['from']}->{link['to']} is invalid")

    known_items = set()
    for profile in growth_client.values():
        if isinstance(profile, dict) and isinstance(profile.get("items"), dict):
            known_items.update(profile["items"].keys())

    groups = {}
    region_ids = set()
    for map_id in sorted(atlas["maps"]):
        meta = atlas["maps"][map_id]
        record = source_records[map_id]
        layout = record.get("layout")
        kind = layout.get("kind", "legacy") if layout else "legacy"
        category = meta["category"]
        if kind == "legacy":
            if category not in ("wild", "dungeon", "test"):
                raise ValueError(f"{path}: {map_id} legacy layout cannot use category {category}")
            if category == "test" and not meta.get("hidden", False):
                raise ValueError(f"{path}: {map_id} test category must be hidden")
        elif kind == "city":
            if category not in ("city", "outpost"):
                raise ValueError(f"{path}: {map_id} city layout cannot use category {category}")
        elif kind != category:
            raise ValueError(f"{path}: {map_id} layout kind {kind} does not match category {category}")
        if meta["continent"] not in continent_ids:
            raise ValueError(f"{path}: {map_id} references unknown continent {meta['continent']}")
        if meta["layer"] > meta["layers"]:
            raise ValueError(f"{path}: {map_id} layer exceeds its layer count")
        group = groups.setdefault(meta["group"], {"layers": meta["layers"], "members": {}})
        if group["layers"] != meta["layers"]:
            raise ValueError(f"{path}: map group {meta['group']} disagrees on layer count")
        if meta["layer"] in group["members"]:
            raise ValueError(f"{path}: map group {meta['group']} repeats layer {meta['layer']}")
        group["members"][meta["layer"]] = map_id
        if meta["recommended_level"][0] > meta["recommended_level"][1]:
            raise ValueError(f"{path}: {map_id} recommended level range is reversed")
        if layout is not None and not meta.get("hidden", False):
            rect = meta["rect"]
            if rect[2] <= 0 or rect[3] <= 0 or rect[0] + rect[2] > 1.0001 or rect[1] + rect[3] > 1.0001:
                raise ValueError(f"{path}: {map_id} atlas rect is empty or outside the continent canvas")
        for region in meta["regions"]:
            if region["id"] in region_ids:
                raise ValueError(f"{path}: duplicate region id {region['id']}")
            region_ids.add(region["id"])
            for x, z in region["polygon_xz"]:
                if not in_bounds(record, x, z, 0.01):
                    raise ValueError(f"{path}: region {region['id']} lies outside {map_id} bounds")
    for name, group in groups.items():
        if sorted(group["members"]) != list(range(1, group["layers"] + 1)):
            raise ValueError(f"{path}: map group {name} layers are not contiguous from 1")

    waypoint_ids = set()
    for waypoint in atlas["waypoints"]:
        if waypoint["id"] in waypoint_ids:
            raise ValueError(f"{path}: duplicate waypoint id {waypoint['id']}")
        waypoint_ids.add(waypoint["id"])
        map_id = waypoint["map"]
        if map_id not in source_records or "layout" not in source_records[map_id]:
            raise ValueError(f"{path}: {waypoint['id']} references map without layout {map_id}")
        record = source_records[map_id]
        layout = record["layout"]
        x, z = waypoint["position_xz"]
        if not in_bounds(record, x, z, -0.25) or not walkable_contains(layout, x, z, 0.02):
            raise ValueError(f"{path}: {waypoint['id']} is not on walkable ground")
        radius = layout.get("character_radius_m", 0.4)
        for blocker in layout["blockers"]:
            if blocker_distance(x, z, blocker) <= radius + 0.05:
                raise ValueError(f"{path}: {waypoint['id']} overlaps blocker {blocker['id']}")
        if not point_in_polygon(x, z, layout["safe_zone"]["polygon_xz"]):
            raise ValueError(f"{path}: {waypoint['id']} must sit inside the safe zone")
        if math.hypot(x - record["spawn_xz_m"][0], z - record["spawn_xz_m"][1]) < 1.5:
            raise ValueError(f"{path}: {waypoint['id']} crowds the map spawn point")
        for portal in portals_server.get(map_id, []):
            if math.hypot(x - portal["position_xz"][0], z - portal["position_xz"][1]) < portal["radius_m"] + 1.0:
                raise ValueError(f"{path}: {waypoint['id']} overlaps portal {portal['id']}")
        for npc in npc_client.get(map_id, []):
            if math.hypot(x - npc["position_xz"][0], z - npc["position_xz"][1]) < npc.get("interaction_radius_m", 2.8) + 0.5:
                raise ValueError(f"{path}: {waypoint['id']} crowds NPC {npc['id']}")

    modes = atlas["travel"]["modes"]
    for mode_name, mode in modes.items():
        if mode["item"] != "":
            if mode["item"] not in known_items:
                raise ValueError(f"{path}: travel mode {mode_name} references unknown item {mode['item']}")
            if mode["item_count"] < 1:
                raise ValueError(f"{path}: travel mode {mode_name} needs a positive item_count")
        elif mode["item_count"] != 0:
            raise ValueError(f"{path}: travel mode {mode_name} declares item_count without an item")
        if mode["gold"] <= 0 and mode["item"] == "":
            raise ValueError(f"{path}: travel mode {mode_name} has no cost")
    waypoint_mode = modes["waypoint"]
    if waypoint_mode["cross_continent_gold"] < waypoint_mode["gold"]:
        raise ValueError(f"{path}: cross-continent waypoint travel cannot be cheaper than local travel")
    random_mode = modes["random"]
    if random_mode["min_distance_m"] <= 0:
        raise ValueError(f"{path}: random travel needs a positive minimum distance")

    pois = {}
    for map_id in sorted(client_maps):
        record = source_records[map_id]
        layout = record.get("layout")
        if not layout:
            continue
        entries = []
        map_meta = atlas["maps"][map_id]
        for npc in npc_client.get(map_id, []):
            entries.append({
                "id": "poi.npc." + poi_suffix(npc["id"], "npc."), "kind": "npc", "map": map_id,
                "display_name": npc["display_name"], "subtitle": npc.get("title", ""),
                "position_xz": npc["position_xz"],
                "details": {"npc_id": npc["id"], "title": npc.get("title", ""),
                            "service": npc.get("service", ""), "quests": list(npc.get("quests", [])),
                            "interaction_radius_m": npc.get("interaction_radius_m", 2.8)},
            })
        server_portals = {portal["id"]: portal for portal in portals_server.get(map_id, [])}
        for portal in portals_client.get(map_id, []):
            rules = server_portals.get(portal["id"], {})
            target_map = rules.get("target_map", "")
            target_name = atlas["maps"].get(target_map, {}).get("short_name", "")
            entries.append({
                "id": "poi.portal." + poi_suffix(portal["id"], "portal."), "kind": "portal", "map": map_id,
                "display_name": portal["display_name"], "subtitle": ("通往 " + target_name) if target_name else "",
                "position_xz": portal["position_xz"],
                "details": {"portal_id": portal["id"], "target_map": target_map, "target_name": target_name,
                            "min_level": rules.get("min_level", 1), "radius_m": portal["radius_m"]},
            })
        for waypoint in atlas["waypoints"]:
            if waypoint["map"] != map_id:
                continue
            entries.append({
                "id": "poi.waypoint." + poi_suffix(waypoint["id"], "waypoint."), "kind": "waypoint", "map": map_id,
                "display_name": waypoint["display_name"], "subtitle": "地图传送阵",
                "position_xz": waypoint["position_xz"],
                "details": {"waypoint_id": waypoint["id"], "unlock": waypoint["unlock"],
                            "order": waypoint["order"], "continent": map_meta["continent"]},
            })
        monster_by_asset = {}
        profile = combat_client.get(map_id, {})
        for monster_id, monster in sorted(profile.get("monsters", {}).items()):
            monster_by_asset.setdefault(monster.get("asset"), (monster_id, monster.get("display_name", monster_id),
                                                               bool(monster.get("boss", False))))
        # Random populations have no fixed camp. Only live sightings should show a pin.
        static_slots = [] if profile.get("random_spawn") else layout.get("slots", [])
        for slot in static_slots:
            roster = []
            unmapped = False
            for entry in slot["roster"]:
                found = monster_by_asset.get(entry["asset"])
                if found is None:
                    # The combat compiler skips boss slots whose roster has no mapped monster.
                    unmapped = True
                    break
                roster.append({"monster": found[0], "name": found[1], "count": entry["count"]})
            if unmapped:
                continue
            suffix = poi_suffix(slot["id"], "slot.")
            if slot["kind"] == "boss":
                name = roster[0]["name"]
                entries.append({
                    "id": "poi.boss." + suffix, "kind": "boss", "map": map_id,
                    "display_name": name, "subtitle": "游荡领主" if slot.get("roam_points_xz") else "秘境领主",
                    "position_xz": slot["position_xz"],
                    "details": {"slot_id": slot["id"], "monster": roster[0]["monster"],
                                "monsters": roster, "group_radius_m": slot["group_radius_m"],
                                "roam_points_xz": slot.get("roam_points_xz", [])},
                })
            else:
                label = "、".join(f"{item['name']}×{item['count']}" for item in roster)
                entries.append({
                    "id": "poi.monster." + suffix, "kind": "monster", "map": map_id,
                    "display_name": label[:40], "subtitle": "怪物据点", "position_xz": slot["position_xz"],
                    "details": {"slot_id": slot["id"], "monster": roster[0]["monster"], "monsters": roster,
                                "group_radius_m": slot["group_radius_m"]},
                })
        for landmark in layout.get("landmarks", []):
            entries.append({
                "id": "poi.landmark." + poi_suffix(landmark["id"], "landmark."), "kind": "landmark",
                "map": map_id, "display_name": landmark["display_name"],
                "subtitle": LANDMARK_KIND_LABELS.get(landmark["kind"], landmark["kind"]),
                "position_xz": landmark["approach_xz"] if profile.get("random_spawn") else landmark["position_xz"],
                "details": {"landmark_id": landmark["id"], "kind": landmark["kind"]},
            })
        order = {"waypoint": 0, "npc": 1, "portal": 2, "boss": 3, "monster": 4, "landmark": 5}
        entries.sort(key=lambda entry: (order[entry["kind"]], entry["id"]))
        pois[map_id] = entries

    client_atlas = {
        "schema_version": 1,
        "world": world,
        "maps": atlas["maps"],
        "waypoints": atlas["waypoints"],
        "travel": atlas["travel"],
        "pois": pois,
    }
    server_atlas = {
        "schema_version": 1,
        "continents": [{"id": c["id"], "display_name": c["display_name"], "status": c["status"]}
                       for c in world["continents"]],
        "maps": {},
        "waypoints": atlas["waypoints"],
        "travel": atlas["travel"],
    }
    for map_id in sorted(atlas["maps"]):
        meta = atlas["maps"][map_id]
        server_meta = {
            "continent": meta["continent"], "category": meta["category"], "group": meta["group"],
            "layer": meta["layer"], "layers": meta["layers"], "regions": meta["regions"],
        }
        if meta.get("forbid"):
            server_meta["forbid"] = meta["forbid"]
        if meta.get("hidden"):
            server_meta["hidden"] = True
        server_atlas["maps"][map_id] = server_meta
    return client_atlas, server_atlas


def compile_maps(schema_path, source, manifest_path, asset_dir, combat_dir=None, monster_dir=None,
                 item_dir=None, growth_dir=None, skill_dir=None, npc_dir=None, quest_dir=None,
                 portal_dir=None, event_dir=None, affix_dir=None, character_dir=None, atlas_dir=None):
    schema = read_json(schema_path)
    Draft202012Validator.check_schema(schema)
    validator = Draft202012Validator(schema)
    manifests = load_manifests(manifest_path)
    asset_dir = Path(asset_dir)

    asset_digests = {}
    client_maps = {}
    server_maps = {}
    source_records = {}
    for path in sorted(Path(source).glob("*.json")):
        record = read_json(path)
        try:
            validator.validate(record)
        except ValidationError as exc:
            raise ValueError(f"{path}:{exc.json_path}: {exc.message}") from exc
        key = record["id"]
        if key in server_maps:
            raise ValueError(f"{path}: duplicate ContentID {key}")
        preview_path, preview_digest = resolve_asset(record["preview_asset"], manifests, asset_dir)
        asset_digests[record["preview_asset"]] = preview_digest
        if any(2 * abs(coord) >= extent for coord, extent in zip(record["spawn_xz_m"], record["bounds_m"], strict=True)):
            raise ValueError(f"{path}: spawn must be inside centered map bounds")

        client_view = {
            "display_name": record["display_name"],
            "preview_asset": preview_path,
        }
        if "layout" in record:
            referenced = validate_layout(path, record, manifests, asset_dir)
            asset_digests.update(referenced)
            public_layout = dict(record["layout"])
            public_layout.pop("portals", None)
            client_view["layout"] = public_layout
        if "scene_glb" in record:
            relative = record["scene_glb"]
            if relative.startswith("/") or ".." in Path(relative).parts or not relative.endswith(".glb"):
                raise ValueError(f"{path}: invalid scene_glb {relative!r}")
            scene_path = asset_dir / relative
            if not scene_path.is_file():
                raise ValueError(f"{path}: missing scene {relative}")
            digest = hashlib.sha256(scene_path.read_bytes()).hexdigest()
            client_view["scene"] = f"res://assets/generated/{relative}"
            client_view["scene_sha256"] = digest
        client_maps[key] = client_view
        source_records[key] = record
        # Server view is a strict whitelist of the boundary Go already owns.
        server_maps[key] = {
            "bounds_m": record["bounds_m"],
            "interest_radius_m": record["interest_radius_m"],
            "spawn_xz_m": record["spawn_xz_m"],
        }
        layout_kind = record.get("layout", {}).get("kind", "legacy")
        if layout_kind != "legacy":
            server_maps[key]["layout_kind"] = layout_kind
    if not server_maps:
        raise ValueError(f"{source}: no map definitions")

    combat_client = {}
    combat_server = {}
    monsters = {}
    skills = load_skill_content(Path(schema_path).parent, skill_dir)
    if skills and (combat_dir is None or monster_dir is None):
        raise ValueError("skill sources require combat and monster sources")
    if combat_dir is not None or monster_dir is not None:
        combat_client, combat_server, monsters = load_combat_content(
            Path(schema_path).parent, monster_dir, combat_dir, manifests, asset_dir, source_records, skills)
    if (item_dir is None) != (growth_dir is None):
        raise ValueError("item and growth sources must be provided together")
    growth_client = {}
    growth_server = {}
    if growth_dir is not None:
        growth_client, growth_server = load_growth_content(
            Path(schema_path).parent, item_dir, growth_dir, manifests, asset_dir, source_records,
            combat_server, monsters, affix_dir=affix_dir)
        # Public drop preview: clients only need the ordered item IDs for each
        # monster, never the authoritative weights or XP values.
        for map_id, profile in growth_server.items():
            client_monsters = combat_client.get(map_id, {}).get("monsters", {})
            for monster_id, reward in profile["monsters"].items():
                drop_ids = [drop["item"] for drop in reward["drops"]]
                if drop_ids and monster_id in client_monsters:
                    client_monsters[monster_id]["drops"] = drop_ids
    if (npc_dir is None) != (quest_dir is None):
        raise ValueError("npc and quest sources must be provided together")
    npc_client = {}
    quest_client = {}
    npc_server = {}
    quest_server = {}
    if npc_dir is not None:
        if combat_dir is None or monster_dir is None:
            raise ValueError("npc and quest sources require combat and monster sources")
        npc_client, quest_client, npc_server, quest_server = load_npc_quest_content(
            Path(schema_path).parent, npc_dir, quest_dir, manifests, asset_dir, source_records,
            combat_server, monsters)
    portals_client = {}
    portals_server = {}
    if portal_dir is not None:
        portals_client, portals_server = load_portal_content(Path(schema_path).parent, portal_dir, source_records)
    events_client = {}
    events_server = {}
    if event_dir is not None:
        events_client, events_server = load_event_content(Path(schema_path).parent, event_dir)
    character_client = None
    character_server = None
    if character_dir is not None:
        quest_records = {}
        for map_quests in quest_server.values():
            for quest in map_quests:
                quest_records[quest["id"]] = quest
        character_client, character_server = load_character_content(
            Path(schema_path).parent, character_dir, skills, quest_records if quest_records else None)
        known_buffs = character_server["buffs"]
        for map_id, profile in combat_server.items():
            for monster_id, monster in profile.get("monsters", {}).items():
                buff_id = monster.get("on_hit_buff")
                if buff_id and buff_id not in known_buffs:
                    raise ValueError(f"{map_id}: monster {monster_id} references unknown buff {buff_id}")

    atlas_client = None
    atlas_server = None
    if atlas_dir is not None:
        if not npc_client or not portals_client or not combat_client:
            raise ValueError("atlas sources require npcs, portals and combat sources")
        atlas_client, atlas_server = load_atlas_content(
            Path(schema_path).parent, atlas_dir, source_records, client_maps, npc_client,
            portals_client, portals_server, combat_client, growth_client)

    fingerprint = {
        "schema_version": 1,
        "client": client_maps,
        "server": server_maps,
        "assets": asset_digests,
    }
    if combat_client or combat_server:
        fingerprint["combat_client"] = combat_client
        fingerprint["combat_server"] = combat_server
    if growth_client or growth_server:
        fingerprint["growth_client"] = growth_client
        fingerprint["growth_server"] = growth_server
    if npc_client or npc_server:
        fingerprint["npc_client"] = npc_client
        fingerprint["npc_server"] = npc_server
    if quest_client or quest_server:
        fingerprint["quest_client"] = quest_client
        fingerprint["quest_server"] = quest_server
    if portals_client or portals_server:
        fingerprint["portals_client"] = portals_client
        fingerprint["portals_server"] = portals_server
    if events_client or events_server:
        fingerprint["events_client"] = events_client
        fingerprint["events_server"] = events_server
    if character_client or character_server:
        fingerprint["character_client"] = character_client
        fingerprint["character_server"] = character_server
    if atlas_client or atlas_server:
        fingerprint["atlas_client"] = atlas_client
        fingerprint["atlas_server"] = atlas_server
    version = hashlib.sha256(json_bytes(fingerprint)).hexdigest()
    client = {"schema_version": 1, "content_version": version, "maps": client_maps}
    server = {"schema_version": 1, "content_version": version, "maps": server_maps}
    if combat_client:
        client["combat"] = combat_client
        server["combat"] = combat_server
    if growth_client:
        client["growth"] = growth_client
        server["growth"] = growth_server
    if npc_client:
        client["npcs"] = npc_client
        server["npcs"] = npc_server
    if quest_client:
        client["quests"] = quest_client
        server["quests"] = quest_server
    if portals_client:
        client["portals"] = portals_client
        server["portals"] = portals_server
    if events_client:
        client["events"] = events_client
        server["events"] = events_server
    if character_client:
        client["character"] = character_client
        server["character"] = character_server
    if atlas_client:
        client["atlas"] = atlas_client
        server["atlas"] = atlas_server
    return client, server


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("schema", type=Path)
    parser.add_argument("source", type=Path)
    parser.add_argument("manifest", type=Path, help="asset manifest JSON file or directory of manifests")
    parser.add_argument("asset_dir", type=Path)
    parser.add_argument("client_output", type=Path)
    parser.add_argument("server_output", type=Path)
    parser.add_argument("--combat", type=Path, help="authoritative combat profile directory")
    parser.add_argument("--monsters", type=Path, help="monster definition directory")
    parser.add_argument("--items", type=Path, help="item definition directory")
    parser.add_argument("--growth", type=Path, help="authoritative growth profile directory")
    parser.add_argument("--affixes", type=Path, help="affix definition directory")
    parser.add_argument("--skills", type=Path, help="skill definition directory")
    parser.add_argument("--npcs", type=Path, help="NPC definition directory")
    parser.add_argument("--quests", type=Path, help="quest definition directory")
    parser.add_argument("--portals", type=Path, help="portal definition directory")
    parser.add_argument("--events", type=Path, help="scheduled event definition directory")
    parser.add_argument("--character", type=Path, help="character core content directory")
    parser.add_argument("--atlas", type=Path, help="world atlas and travel rule directory")
    args = parser.parse_args()

    try:
        client, server = compile_maps(args.schema, args.source, args.manifest, args.asset_dir,
                                      combat_dir=args.combat, monster_dir=args.monsters,
                                      item_dir=args.items, growth_dir=args.growth,
                                      skill_dir=args.skills, npc_dir=args.npcs, quest_dir=args.quests,
                                      portal_dir=args.portals, event_dir=args.events,
                                      affix_dir=args.affixes, character_dir=args.character,
                                      atlas_dir=args.atlas)
        write_bundle(args.client_output, client)
        write_bundle(args.server_output, server)
    except (KeyError, OSError, ValueError, SchemaError) as exc:
        parser.exit(1, f"Content build failed: {exc}\n")
    print(f"Compiled {len(client['maps'])} map(s), version {client['content_version']}")


if __name__ == "__main__":
    main()
