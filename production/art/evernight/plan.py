import math
import random

SIZE = 176
# Rune-bound sanctuary plaza. Every city service (stalls, waypoint, wayfinder)
# sits inside this circle so the whole safe zone fits in a couple of steps.
RADIUS = 16.0
STATION_RING = RADIUS - 4.6
ROAD_HALF_WIDTH = 3.58
HOUSE_HALF_WIDTH = 4.31
HOUSE_RING = 32.5
HOUSE_BLOCKER_RADIUS = 3.9
ROAD_END = 75.0
# Moonstone mosaic disc and its middle brass ring, kept proportional to the rim.
MOSAIC_RADIUS = round(RADIUS * 9.145 / 44.41, 3)
MID_RING_RADIUS = round(RADIUS * 26.8 / 44.41, 3)
SPAWN = (-2.905, 2.913)
# Arrival point for town returns; the waypoint disc sits north-west of it.
RETURN = (6.0, 8.0)
WAYPOINT = (-10.5, 10.0)
WAYFINDER = (-7.0, 10.0)
WAYFINDER_FACING = (0.5735, -0.8192)
# River: flat land ends 6.9 m from the waterline on each bank.
RIVER_BASE = 60.0
RIVER_BANK = 6.9
OUTER_MARGIN = 7.15
OUTER_RADIUS = 87.5
ISLAND_SEGMENTS = 64
GATES = [
    ("bonecrypt", -150, "44fa87"),
    ("mire", 150, "23eadb"),
    ("forge", 30, "ff5415"),
    ("frost", -30, "65cfff"),
    ("abyss", -90, "c45aff"),
]
STATIONS = {
    "merchant_ilya": 48,
    "captain_elowen": 132,
    "healer_sera": -132,
    "quartermaster_bran": -48,
}


def polar(radius, angle):
    return [round(radius * f(angle), 4) for f in (math.cos, math.sin)]


def station(name):
    angle = math.radians(STATIONS[name] - 35)
    return dict(position_xz=polar(STATION_RING, angle), facing_xz=polar(-1, angle))


def stall_blockers(name):
    """Circles around a market stall: back awning, outer corners and side
    counters. The front aisle toward the keeper stays open."""
    entry = station(name)
    px, pz = entry["position_xz"]
    fx, fz = entry["facing_xz"]
    tx, tz = fz, -fx
    result = []
    for u, s, radius in ((0.0, -2.1, 1.35), (-1.6, -2.5, 1.1), (1.6, -2.5, 1.1), (-1.85, -0.35, 1.3), (1.85, -0.35, 1.3)):
        result.append({"center_xz": [round(px + u * tx + s * fx, 4), round(pz + u * tz + s * fz, 4)],
                       "radius_m": radius})
    return result


def path(degrees):
    angle = math.radians(degrees - 35)
    radii = [RADIUS - 1.41 + 2 * i for i in range(int((ROAD_END - RADIUS + 1.41) / 2) + 1)]
    return [polar(r, angle + .038 * math.sin((r - 43) * math.pi / 16)) for r in radii]


def house_angles():
    """Guildhall bearings in the generator's frame (polar + 35 deg).

    The four 60-degree sectors between gates hold two halls each; the wide
    120-degree east sector keeps a six-hall terrace. End halls clear the
    causeways by ROAD_HALF_WIDTH + HOUSE_HALF_WIDTH + 1.2 m.
    """
    roads = sorted((deg - 35) % 360 for _, deg, _ in GATES)
    clearance = math.degrees(math.asin((ROAD_HALF_WIDTH + HOUSE_HALF_WIDTH + 1.2) / HOUSE_RING))
    result = []
    for index, start in enumerate(roads):
        end = roads[(index + 1) % len(roads)]
        if end <= start:
            end += 360
        gap = end - start
        count = 6 if gap >= 100 else 2
        usable = gap - 2 * clearance
        for k in range(count):
            result.append((start + clearance + usable * k / (count - 1) + 35) % 360)
    return [round(value, 2) for value in result]


def house_centres():
    return [polar(HOUSE_RING, math.radians(deg) - math.radians(35)) for deg in house_angles()]


def house_blockers():
    """Two circles per hall cover its body, turrets and front steps."""
    blockers = []
    for hx, hz in house_centres():
        r = math.hypot(hx, hz)
        rx, rz = hx / r, hz / r
        tx, tz = -rz, rx
        for side in (-1, 1):
            blockers.append({"center_xz": [round(hx - 0.3 * rx + side * 0.6 * tx, 4),
                                           round(hz - 0.3 * rz + side * 0.6 * tz, 4)],
                             "radius_m": HOUSE_BLOCKER_RADIUS})
    return blockers


def waterline(angle):
    return RIVER_BASE + 1.8 * math.sin(7 * angle) + 1.2 * math.cos(11 * angle)


def island_polygon():
    """Walkable inner island up to the river bank; vertices hug local minima
    of the bank so every chord stays on flat ground."""
    step = math.tau / ISLAND_SEGMENTS
    polygon = []
    for index in range(ISLAND_SEGMENTS):
        angle = index * step
        low = min(waterline(angle + step * (k / 64 - 0.5)) for k in range(65))
        polygon.append(polar(low - RIVER_BANK - 0.05, angle))
    return polygon


def outer_sector_polygon(start_deg, end_deg):
    """Walkable outer land between two adjacent gate causeways (degrees)."""
    gap = end_deg - start_deg
    outer_steps = max(4, int(round(gap / 5.0)))
    inner_steps = max(4, int(round(gap / 4.0)))
    outer = [polar(OUTER_RADIUS, math.radians(start_deg + gap * k / outer_steps)) for k in range(outer_steps + 1)]
    inner = [polar(waterline(math.radians(start_deg + gap * k / inner_steps)) + OUTER_MARGIN,
                   math.radians(start_deg + gap * k / inner_steps)) for k in range(inner_steps + 1)]
    return outer + inner[::-1]


def screen(u, v):
    az = math.radians(35)
    return [u * math.cos(az) + v * math.sin(az), v * math.cos(az) - u * math.sin(az)]


def landscape(seed=416):
    """Deterministic scatter of trees, rocks, boulders and ferns around the city.

    Shared by the Blender generator (visual props) and the content compiler
    (solid blockers) so what the player sees is what stops them.
    """
    rng = random.Random(seed)
    houses = house_centres()
    road_points = [point for _, degrees, _ in GATES for point in path(degrees)]
    items = []
    for index in range(2180):
        x, z = rng.uniform(-87, 87), rng.uniform(-87, 87)
        height = rng.uniform(2.2, 7.6)
        r, a = math.hypot(x, z), math.atan2(z, x)
        if r < RADIUS + 2.6 or r > OUTER_RADIUS - 4.0 or abs(r - waterline(a)) < 6.9:
            continue
        if any(math.hypot(x - u, z - v) < 6 for u, v in road_points):
            continue
        u, v = screen(x, -z)
        if 5.9 < abs(u) < 11.5 and 57 < v < 66.2:
            continue
        forge = u > 24 and v < -18
        if index % 2 or forge:
            w = rng.uniform(0.6, 2.4)
            scale = w * 0.93
            if any(math.hypot(x - hx, z - hz) < 4.6 + 0.85 * scale for hx, hz in houses):
                continue
            items.append({"kind": "rock", "x": round(x, 3), "z": round(z, 3), "scale": round(scale, 4), "yaw": a})
            if index % 3 == 0:
                items.append({"kind": "boulder", "x": round(x + w * 0.56, 3), "z": round(z + w * 0.38, 3),
                              "scale": round(10 * w, 4), "yaw": a})
            if forge and index % 5 == 0:
                items.append({"kind": "ember_light", "x": round(x, 3), "z": round(z, 3)})
        else:
            if any(math.hypot(x - hx, z - hz) < 6.7 for hx, hz in houses):
                continue
            items.append({"kind": "tree", "x": round(x, 3), "z": round(z, 3), "scale": round(height / 6.3, 4), "yaw": a * 8})
            items.append({"kind": "fern", "x": round(x + 0.66, 3), "z": round(z + 0.47, 3),
                          "scale": round(rng.uniform(1.3, 2.3), 4), "yaw": a})
    return items


def landscape_blockers():
    blockers = []
    for item in landscape():
        if item["kind"] == "rock":
            radius, height = 0.85 * item["scale"], 1.76 * item["scale"]
        elif item["kind"] == "boulder":
            radius, height = 0.07 * item["scale"], 0.033 * item["scale"]
        elif item["kind"] == "tree":
            radius, height = 0.45 * item["scale"], 8.86 * item["scale"]
        else:
            continue
        blockers.append({"center_xz": [item["x"], item["z"]],
                         "radius_m": round(max(radius, 0.2), 2),
                         "height_m": round(min(max(height, 0.3), 11.0), 2)})
    return blockers
