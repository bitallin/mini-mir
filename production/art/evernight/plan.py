import math

SIZE = 176
RADIUS = math.sqrt(.2 * SIZE**2 / math.pi)
SPAWN = (-2.905, 2.913)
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
    return dict(position_xz=polar(RADIUS - 4.6, angle), facing_xz=polar(-1, angle))


def path(degrees):
    angle = math.radians(degrees - 35)
    return [polar(r, angle + .038 * math.sin((r - 43) * math.pi / 16)) for r in range(43, 76, 2)]
