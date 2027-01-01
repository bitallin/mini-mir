"""Embermoon regalia. Dimensions in units of rest height before fitting to the rig."""

from math import cos, pi, radians, sin

from mathutils import Euler

SIDES = ((".l", -1), (".r", 1))
IRON, BLACK, GOLD, BONE = "414558", "16142a", "ffbd56", "fff1c6"


class Regalia:
    def __init__(self, out, glow):
        self.out = out
        self.glow = glow

    def rod(self, bone, color, points, widths, sides=6):
        self.out.taper(int(color == self.glow), color, bone, points, widths, sides, smooth=False)

    def fin(self, bone, color, start, end, width):
        self.rod(bone, color, [start, end], [width, 0.003], 5)

    def stone(self, bone, color, center, radii):
        self.out.octa(int(color == self.glow), color, bone, center, *radii)

    def shell(self, bone, color, x, y, rings, sides=10):
        self.out.loft(
            int(color == self.glow), color, bone, [(x, y, z, w, d) for z, w, d in rings], sides, smooth=False
        )

    def arc(self, bone, color, center, radius, width, start=0, end=360, count=24):
        x, y, z = center
        angles = [radians(start + (end - start) * i / count) for i in range(count + 1)]
        self.rod(
            bone, color, [(x + radius * cos(a), y, z + radius * sin(a)) for a in angles], [width] * len(angles), 5
        )

    def court(self, name, bulk):
        bishop = name == "bishop_morgen"
        frost = name == "frost_duchess"
        trim = "c2ebff" if frost else GOLD
        plate = "43628d" if frost else "365257" if bishop else "533878"
        silk = "932343" if bishop else "233370" if frost else "492266"
        gem = self.glow
        # Fluted mantle and contrasting lining, with a weighted train.
        self.shell("hips", BLACK, 0, 0, [(0, 0.215, 0.16), (0.23, 0.159, 0.12), (0.53, 0.084, 0.08)], 14)
        for i in range(-4, 5):
            a = i * pi / 5
            x, y = sin(a), cos(a)
            self.rod(
                "hips",
                silk if i % 2 else plate,
                [
                    (0.092 * x, 0.078 * y, 0.53),
                    (0.14 * x, 0.107 * y, 0.29),
                    (0.235 * x, 0.167 * y, 0.04 + 0.018 * (i % 2)),
                ],
                [0.03, 0.055, 0.069],
            )
            self.fin("hips", trim, (0.15 * x, 0.134 * y, 0.33), (0.298 * x, 0.223 * y, 0.038), 0.018)
        self.shell(
            "spine",
            plate,
            0,
            0,
            [(0.46, 0.14, 0.103), (0.57, 0.091, 0.075), (0.72, 0.19, 0.13), (0.785, 0.17, 0.09)],
        )
        for z, w in ((0.49, 0.15), (0.55, 0.12), (0.68, 0.17), (0.75, 0.21)):
            self.shell(
                "spine", trim, 0, 0, [(z - 0.024, w * 0.85, w * 0.64), (z, w, w * 0.74), (z + 0.012, w, w * 0.7)]
            )
        for side, s in SIDES:
            arm = "upper_arm" + side
            fore = "forearm" + side
            x = 0.275 * s * bulk
            self.rod(arm, BLACK, [(0.18 * s, 0, 0.78), (0.255 * s * bulk, 0.025, 0.59)], [0.075, 0.048])
            self.rod(
                fore,
                plate,
                [(0.255 * s * bulk, 0.025, 0.64), (x, 0.05, 0.581), (x, 0.078, 0.46)],
                [0.065, 0.08, 0.041],
            )
            self.shell(fore, trim, x, 0.064, [(0.49, 0.06, 0.056), (0.52, 0.067, 0.061)], 8)
            self.stone("hand" + side, IRON, (x, 0.082, 0.46), (0.061, 0.083, 0.063))
            for i in range(3):
                z = 0.68 + 0.047 * i
                w = 0.098 + 0.013 * i
                self.shell(
                    arm,
                    plate if i != 1 else trim,
                    0.215 * s * bulk,
                    0,
                    [(z, w, 0.137), (z + 0.022, w * 1.12, 0.15), (z + 0.085, 0.05, 0.073)],
                    8,
                )
                self.fin(
                    arm,
                    trim if i == 2 else plate,
                    (0.23 * s, 0, z + 0.022),
                    ((0.33 + 0.04 * i) * s, -0.095, z + 0.072 + i * 0.028),
                    0.06,
                )
            self.stone(arm, gem, (0.251 * s, 0.134, 0.772), (0.033, 0.056, 0.032))
            for i in range(3):
                t = s * (0.1 + 0.072 * i)
                self.rod(
                    "cape_01",
                    silk if i != 2 else trim,
                    [
                        (t * 0.65, -0.11, 0.79),
                        (t, -0.214, 0.56),
                        (t * 1.38, -0.334, 0.27),
                        (t * 1.65, -0.497, 0.054 + i * 0.06),
                    ],
                    [0.069, 0.098, 0.095, 0.009],
                )
            self.fin("head", trim, (s * 0.064, 0.032, 0.942), (s * 0.146, -0.06, 1.062), 0.042)
            self.fin("head", gem, (s * 0.019, 0.119, 0.903), (s * 0.088, 0.096, 0.927), 0.015)
        self.stone("chest", trim, (0, 0.123, 0.728), (0.078, 0.106, 0.046))
        self.stone("chest", gem, (0, 0.157, 0.733), (0.044, 0.067, 0.037))
        self.shell("neck", BLACK, 0, 0, [(0.71, 0.082, 0.08), (0.891, 0.063, 0.06)])
        self.shell(
            "head",
            BONE if bishop else BLACK,
            0,
            0.025,
            [(0.817, 0.043, 0.064), (0.89, 0.087, 0.093), (0.962, 0.087, 0.084), (1, 0.038, 0.046)],
        )
        self.shell("head", plate, 0, 0, [(0.92, 0.111, 0.117), (0.964, 0.104, 0.11), (1.015, 0.036, 0.057)])
        self.fin("head", trim, (0, 0.134, 0.959), (0, 0.133, 0.846), 0.032)
        x = 0.275 * bulk
        self.rod("weapon_r", trim, [(x, 0.085, 0.073), (x, 0.085, 0.914)], [0.017, 0.021])
        for z in (0.09, 0.376, 0.55, 0.826):
            self.stone("weapon_r", GOLD if bishop else plate, (x, 0.085, z), (0.039, 0.064, 0.039))
        if bishop:
            self.arc("halo", GOLD, (0, -0.169, 0.895), 0.225, 0.018)
            self.arc("halo", gem, (0, -0.166, 0.895), 0.191, 0.008)
            for i in range(16):
                a = pi * i / 8
                self.fin(
                    "halo",
                    GOLD,
                    (0.219 * cos(a), -0.17, 0.895 + 0.219 * sin(a)),
                    ((0.29 + 0.06 * (i % 2)) * cos(a), -0.18, 0.895 + (0.29 + 0.06 * (i % 2)) * sin(a)),
                    0.026,
                )
            self.shell("head", "9b2036", 0, 0, [(0.941, 0.099, 0.1), (1.04, 0.125, 0.08), (1.154, 0.012, 0.046)])
            self.fin("head", GOLD, (0, 0.106, 0.955), (0, 0.036, 1.167), 0.031)
            self.arc("weapon_r", GOLD, (x, 0.085, 0.989), 0.102, 0.021, -90, 219, 16)
            self.stone("weapon_r", gem, (x, 0.085, 0.989), (0.053, 0.088, 0.05))
            self.rod("hand.l", GOLD, [(-x, 0.1, 0.46), (-x, 0.1, 0.29)], [0.01, 0.009])
            self.shell("hand.l", GOLD, -x, 0.1, [(0.17, 0.01, 0.01), (0.23, 0.085, 0.085), (0.27, 0.065, 0.065)])
            self.stone("hand.l", gem, (-x, 0.1, 0.281), (0.068, 0.12, 0.069))
        elif frost:
            for side, s in SIDES:
                wing = "wing" + side
                self.rod(
                    wing,
                    plate,
                    [(0.1 * s, -0.12, 0.74), (0.37 * s, -0.17, 1), (0.68 * s, -0.22, 1.136)],
                    [0.082, 0.063, 0.005],
                )
                for i in range(10):
                    t = i / 9
                    a = ((0.15 + 0.41 * t) * s, -0.155, 0.76 + 0.326 * t)
                    b = ((0.245 + 0.457 * t) * s, -0.235, 0.543 + 0.506 * t)
                    tip = ((0.31 + 0.55 * t) * s, -0.39, 0.227 + 0.91 * t)
                    self.rod(wing, "19264c" if i % 2 else plate, [a, b, tip], [0.048, 0.067, 0.003], 5)
                    self.fin(wing, trim if i % 3 else gem, (b[0], b[1] - 0.048, b[2]), tip, 0.03)
                    self.fin(wing, "7ba3ce", (a[0], -0.15, a[2] + 0.053), b, 0.045)
                self.rod(
                    "head",
                    trim,
                    [(s * 0.079, 0.021, 0.96), (s * 0.101, -0.053, 0.828), (s * 0.142, -0.171, 0.59)],
                    [0.045, 0.058, 0.005],
                )
                self.fin("weapon_r", trim, (x, 0.084, 0.827), (x + s * 0.082, 0.084, 1.024), 0.035)
            self.stone("weapon_r", gem, (x, 0.085, 0.997), (0.048, 0.211, 0.044))
            self.stone("head", gem, (0, 0.088, 1.008), (0.038, 0.122, 0.032))
        else:
            self.out.ellipsoid(0, BLACK, "halo", (0, -0.215, 0.891), (0.249, 0.046, 0.25), 6, 20, smooth=False)
            for i in range(6):
                self.arc("halo", gem, (0, -0.215, 0.891), 0.261, 0.014, 60 * i + 3, 60 * i + 57, 6)
                a = pi * i / 3
                self.stone("halo", GOLD, (0.294 * cos(a), -0.215, 0.891 + 0.294 * sin(a)), (0.032, 0.058, 0.028))
            for s in (-1, 1):
                self.rod(
                    "head",
                    GOLD,
                    [(s * 0.063, 0, 0.943), (s * 0.184, 0, 1.036), (s * 0.14, 0, 1.172)],
                    [0.042, 0.033, 0.003],
                )
                self.rod(
                    "weapon_r",
                    trim,
                    [(x, 0.085, 0.934), (x + s * 0.15, 0.085, 0.88), (x + s * 0.248, 0.085, 0.69)],
                    [0.047, 0.061, 0.003],
                )
                self.fin("weapon_r", gem, (x + s * 0.142, 0.114, 0.851), (x + s * 0.248, 0.086, 0.69), 0.039)

    def foundry(self):
        fire, copper = self.glow, "d46d36"
        self.shell("hips", BLACK, 0, 0, [(0.31, 0.18, 0.12), (0.47, 0.246, 0.157), (0.58, 0.19, 0.14)])
        self.shell("chest", IRON, 0, 0, [(0.47, 0.188, 0.145), (0.695, 0.342, 0.217), (0.815, 0.304, 0.17)])
        self.arc("core", copper, (0, 0.211, 0.652), 0.144, 0.032, count=12)
        self.stone("core", fire, (0, 0.213, 0.652), (0.151, 0.155, 0.07))
        for i in range(-2, 3):
            self.out.box(0, BLACK, "core", (0.047 * i, 0.262, 0.651), (0.021, 0.044, 0.281 - 0.04 * abs(i)))
        self.shell("head", BLACK, 0, 0.093, [(0.744, 0.092, 0.1), (0.86, 0.119, 0.129), (0.947, 0.077, 0.086)], 8)
        self.stone("head", fire, (0, 0.212, 0.841), (0.104, 0.024, 0.028))
        for side, s in SIDES:
            self.rod(
                "head",
                copper,
                [
                    (s * 0.08, 0.08, 0.88),
                    (s * 0.182, 0.068, 0.97),
                    (s * 0.215, 0.184, 0.931),
                    (s * 0.158, 0.236, 0.856),
                ],
                [0.06, 0.052, 0.035, 0.004],
                8,
            )
            self.shell("leg_upper" + side, IRON, s * 0.158, 0, [(0.18, 0.09, 0.101), (0.42, 0.13, 0.113)], 8)
            shin = "leg_lower" + side
            self.shell(
                shin,
                BLACK,
                s * 0.17,
                0.035,
                [(0, 0.151, 0.19), (0.069, 0.152, 0.195), (0.12, 0.106, 0.12), (0.28, 0.135, 0.139)],
                8,
            )
            self.shell(shin, copper, s * 0.17, 0.035, [(0.199, 0.123, 0.136), (0.237, 0.146, 0.155)], 8)
            arm = "arm_upper" + side
            fist = "arm_lower" + side
            self.rod(arm, BLACK, [(s * 0.28, 0, 0.79), (s * 0.411, 0.03, 0.51)], [0.16, 0.107], 8)
            for j in range(3):
                x = s * (0.429 - 0.051 * j)
                z = 0.635 + 0.081 * j
                self.shell(arm, copper, x, 0, [(z, 0.139, 0.184), (z + 0.034, 0.158, 0.2)], 8)
                self.shell(arm, IRON, x, 0, [(z + 0.027, 0.16, 0.204), (z + 0.109, 0.115, 0.161)], 8)
                self.stone(arm, fire, (x, 0.194, z + 0.051), (0.022, 0.047, 0.022))
            for j in range(2):
                x = s * (0.19 + j * 0.144)
                z = 1.082 - 0.082 * j
                self.shell("chest", BLACK, x, -0.143, [(0.693, 0.086, 0.081), (z, 0.076, 0.077)], 8)
                self.shell("chest", copper, x, -0.143, [(z - 0.049, 0.081, 0.081), (z, 0.089, 0.089)], 8)
                self.shell("chest", fire, x, -0.143, [(z, 0.068, 0.068), (z + 0.012, 0.063, 0.064)], 8)
                self.fin("chest", fire, (x, -0.143, z), (x, -0.214, z + 0.1), 0.032)
            w = 0.193 if s == 1 else 0.142
            x = 0.476 * s
            self.shell(
                fist, BLACK, x, 0.089, [(0.169, w * 0.76, w), (0.232, w, w * 1.16), (0.56, w * 0.7, w * 0.72)], 8
            )
            for j in range(4):
                z = 0.237 + 0.078 * j
                r = w * (1 - 0.083 * j)
                self.shell(fist, fire, x, 0.089, [(z, r, r * 1.19), (z + 0.025, r, r * 1.19)], 8)
                self.shell(
                    fist,
                    copper if j == 3 else IRON,
                    x,
                    0.089,
                    [(z + 0.024, r * 1.12, r * 1.27), (z + 0.076, r * 1.06, r * 1.22)],
                    8,
                )
            for j in (-1, 0, 1):
                self.fin(fist, copper, (x + 0.086 * j, 0.198, 0.233), (x + 0.086 * j, 0.237, 0.094), 0.053)

    def marsh(self):
        jade, moss, bloom = "206560", "96aa4b", self.glow
        self.out.ellipsoid(0, jade, "body", (0, -0.081, 0.393), (0.568, 0.744, 0.392), 7, 14)
        self.out.ellipsoid(0, "315555", "head", (0, 0.515, 0.439), (0.544, 0.513, 0.213), 5, 12)
        self.out.ellipsoid(0, "6c2941", "jaw", (0, 0.561, 0.269), (0.51, 0.47, 0.116), 4, 12)
        self.out.ellipsoid(1, bloom, "throat", (0, 0.644, 0.2), (0.363, 0.319, 0.161), 4, 10)
        for j in range(-7, 8):
            a = j * 0.202
            x, y = 0.494 * sin(a), 0.531 + 0.482 * cos(a)
            self.fin("head", BONE, (x, y, 0.4), (x, y + 0.027, 0.265 - 0.059 * (j % 2)), 0.033)
            self.fin("jaw", "eab175", (x * 0.96, y, 0.247), (x * 0.989, y + 0.048, 0.356), 0.027)
        for side, s in SIDES:
            self.rod(
                "head",
                moss,
                [(0.18 * s, 0.74, 0.537), (0.34 * s, 0.634, 0.686), (0.465 * s, 0.369, 0.858)],
                [0.134, 0.141, 0.007],
            )
            self.stone("head", bloom, (0.318 * s, 0.788, 0.619), (0.112, 0.062, 0.067))
            self.stone("head", BLACK, (0.317 * s, 0.846, 0.62), (0.015, 0.051, 0.012))
            for i in range(5):
                y = 0.35 - 0.208 * i
                self.rod(
                    "back",
                    jade if i % 2 else moss,
                    [
                        (0.101 * s, y, 0.629),
                        (0.401 * s, y - 0.106, 0.649),
                        (0.705 * s, y - 0.307, 0.763 - i * 0.044),
                    ],
                    [0.146, 0.129, 0.006],
                )
                self.fin(
                    "back", BONE, (0.41 * s, y - 0.141, 0.716), (0.705 * s, y - 0.307, 0.763 - i * 0.044), 0.049
                )
            for front in (True, False):
                leg = ("leg_fore" if front else "leg_hind") + side
                y = 0.493 if front else -0.438
                self.rod(
                    leg,
                    jade,
                    [(s * 0.346, y, 0.405), (s * 0.633, y - 0.225, 0.285), (s * 0.742, y + 0.159, 0.083)],
                    [0.148, 0.178 if front else 0.251, 0.081],
                    8,
                )
                for j in (-1, 0, 1):
                    self.rod(
                        leg,
                        moss,
                        [
                            (s * 0.718, y + 0.149, 0.086),
                            (s * (0.767 + 0.093 * j), y + 0.327, 0.044),
                            (s * (0.8 + 0.128 * j), y + 0.481, 0.015),
                        ],
                        [0.057, 0.042, 0.012],
                    )
        for i in range(9):
            a = 2 * pi * i / 9
            x, y = cos(a), sin(a)
            self.rod(
                "back",
                "763858",
                [(0, -0.18, 0.617), (0.276 * x, 0.302 * y - 0.18, 0.768), (0.389 * x, 0.444 * y - 0.18, 0.997)],
                [0.069, 0.128, 0.004],
            )
            self.out.ellipsoid(
                1,
                bloom,
                "back",
                (0.183 * x, 0.189 * y - 0.18, 0.816 + 0.062 * (i % 2)),
                (0.081, 0.083, 0.112),
                4,
                7,
            )
        self.stone("back", bloom, (0, -0.18, 0.873), (0.131, 0.222, 0.131))


def sculpt(name, spec, out, bones):
    bulk = spec["geometry"]["bulk"]
    regalia = Regalia(out, "fff3b3")
    if name == "forge_tyrant":
        regalia.foundry()
    elif name == "mire_matriarch":
        regalia.marsh()
    else:
        regalia.court(name, bulk)
    h = spec["geometry"]["height_m"]
    if name == "frost_duchess":
        for side, s in SIDES:
            bones.append(
                ("wing" + side, (s * 0.106 * h, -0.12 * h, 0.74 * h), (s * 0.42 * h, -0.17 * h, h), "chest", True)
            )
    # Fit pivots with the mesh, including the crown above the old rest pose.
    scale = 1 / max(v[2] for v in out.builder.vertices)

    def fit(p):
        x, y, z = p
        if name == "forge_tyrant":
            x /= bulk
        return x * scale, y * scale, z * scale

    return [(n, fit(a), fit(b), parent, deform) for n, a, b, parent, deform in bones]


def choreograph(name, armature, actions):
    # Rotations authored in model axes, converted to each joint's rest basis.
    def pose(bone, keys, clip="attack"):
        rest = armature.data.bones[bone].matrix_local.to_3x3().normalized()
        track = {}
        previous = Euler()
        for frame, degrees in keys:
            rot = Euler(tuple(map(radians, degrees))).to_matrix()
            previous = (rest.transposed() @ rot @ rest).to_euler("XYZ", previous)
            track[frame] = {"rotation_euler": tuple(previous)}
        actions[clip][bone] = track

    actions["attack"] = {}
    actions["death"] = {}
    zero = (0, 0, 0)

    def strike(bone, gather, release):
        pose(bone, [(0, zero), (11, gather), (14, gather), (18, release), (20, release), (24, zero)])

    if name == "forge_tyrant":
        strike("chest", (-16, -9, 22), (24, 6, -14))
        strike("arm_upper.r", (139, -21, 0), (-10, 0, 0))
        strike("arm_lower.r", (39, 0, 0), (12, 0, 0))
        strike("arm_upper.l", (43, 32, 0), (15, 8, 0))
    elif name == "mire_matriarch":
        strike("head", (24, 0, 0), (-15, 0, 0))
        strike("jaw", (-51, 0, 0), (-4, 0, 0))
        strike("back", (-18, 0, 0), (19, 0, 0))
        strike("throat", (-27, 0, 0), (6, 0, 0))
        for frame, key in actions["attack"]["throat"].items():
            key["scale"] = (1.36, 1.14, 1.29) if frame in (11, 14) else (1.0, 1.0, 1.0)
    elif name == "bishop_morgen":
        strike("chest", (-13, 0, -11), (18, 0, 8))
        strike("upper_arm.l", (64, 58, 0), (77, 14, 0))
        strike("upper_arm.r", (92, -14, 0), (9, -10, 0))
        strike("weapon_r", (-115, 10, 0), (-37, 10, 0))
        strike("halo", (0, 48, 0), (0, -19, 0))
    elif name == "frost_duchess":
        strike("chest", (-11, 0, -36), (19, 0, 24))
        strike("upper_arm.r", (97, -41, 0), (74, 8, 20))
        strike("weapon_r", (-132, 0, 0), (-157, 0, 0))
        strike("upper_arm.l", (14, 36, 0), (21, 64, 0))
        for side, s in SIDES:
            strike("wing" + side, (0, -28 * s, -32 * s), (0, 22 * s, 39 * s))
            for clip in ("idle", "move"):
                pose("wing" + side, [(0, zero), (15, (0, 9 * s, -12 * s)), (30, zero)], clip)
    else:
        strike("chest", (-12, 0, -56), (17, 0, 49))
        strike("upper_arm.r", (40, -79, 0), (69, -21, 15))
        strike("weapon_r", (-84, 0, 0), (-141, 0, 0))
        strike("upper_arm.l", (47, 68, 0), (7, 9, 0))
        strike("halo", (0, 67, 0), (0, -47, 0))

    # Bespoke one-second death tableaux. The clips keep the shared 30 fps,
    # 30-frame contract and hand off directly to the lightweight material
    # dissolve / floor fracture controlled by BossPresentation.
    def death(bone, keys, scales=None):
        rest = armature.data.bones[bone].matrix_local.to_3x3().normalized()
        track = {}
        previous = Euler()
        for frame, degrees in keys:
            rot = Euler(tuple(map(radians, degrees))).to_matrix()
            previous = (rest.transposed() @ rot @ rest).to_euler("XYZ", previous)
            track[frame] = {"rotation_euler": tuple(previous)}
        for frame, value in (scales or {}).items():
            track.setdefault(frame, {})["scale"] = value
        actions["death"][bone] = track

    if name == "bishop_morgen":
        # Arms open into a final benediction while the reliquary halo slips,
        # the knees give way and the mitre folds toward the nave floor.
        death("root", [(0, zero), (8, (-4, 0, 0)), (18, (10, 0, -1)), (30, (30, 0, -5))])
        death("hips", [(0, zero), (8, (-8, 0, 0)), (18, (12, 0, -4)), (30, (24, 0, -8))])
        death("chest", [(0, zero), (8, (-12, 0, 6)), (18, (18, 0, -5)), (30, (36, 0, -11))])
        death("head", [(0, zero), (8, (8, 0, 0)), (18, (26, 0, 5)), (30, (46, 0, 11))])
        death("upper_arm.l", [(0, zero), (8, (38, 24, 0)), (18, (68, 40, 0)), (30, (88, 50, 0))])
        death("forearm.l", [(0, zero), (8, (-10, 0, 0)), (18, (-24, 0, 0)), (30, (-36, 0, 0))])
        death("upper_arm.r", [(0, zero), (8, (54, -28, 0)), (18, (68, -14, 0)), (30, (48, 4, 0))])
        death("forearm.r", [(0, zero), (8, (18, 0, 0)), (18, (36, 0, 0)), (30, (56, 0, 0))])
        death("weapon_r", [(0, zero), (8, (-24, 8, 0)), (18, (-58, 10, 0)), (30, (-92, 12, 0))])
        death("halo", [(0, zero), (8, (0, 8, 18)), (18, (10, 24, 40)), (30, (28, 38, 68))])
        death("cape_01", [(0, zero), (8, (10, 0, 2)), (18, (24, 0, 8)), (30, (38, 0, 14))])
        death("cape_02", [(0, zero), (8, (8, 0, -2)), (18, (20, 0, -6)), (30, (34, 0, -12))])
        death("thigh.l", [(0, zero), (8, (-8, 0, 4)), (18, (-24, 0, 10)), (30, (-36, 0, 14))])
        death("thigh.r", [(0, zero), (8, (-4, 0, -4)), (18, (-12, 0, -10)), (30, (-20, 0, -14))])
        death("shin.l", [(0, zero), (8, (12, 0, 0)), (18, (34, 0, 0)), (30, (52, 0, 0))])
        death("shin.r", [(0, zero), (8, (10, 0, 0)), (18, (26, 0, 0)), (30, (42, 0, 0))])
    elif name == "mire_matriarch":
        # The brood sac hisses empty, the maw locks open, spine ridges fold
        # inward and both rear haunches sink into the mire.
        death("root", [(0, zero), (8, (-3, 0, 0)), (18, (-10, 0, 1)), (30, (-20, 0, 4))])
        death("body", [(0, zero), (8, (4, 0, 0)), (18, (12, 0, 0)), (30, (22, 0, -3))])
        death("back", [(0, zero), (8, (8, 0, 0)), (18, (20, 0, 4)), (30, (34, 0, 6))])
        death("head", [(0, zero), (8, (8, 0, 0)), (18, (22, 0, -4)), (30, (36, 0, -8))])
        death("jaw", [(0, zero), (8, (12, 0, 0)), (18, (30, 0, 0)), (30, (48, 0, 0))])
        death("throat", [(0, zero), (8, (12, 0, 0)), (18, (-8, 0, 0)), (30, (-18, 0, 0))],
              scales={0: (1.0, 1.0, 1.0), 8: (1.18, 1.10, 1.16),
                      18: (0.72, 0.58, 0.72), 30: (0.38, 0.25, 0.40)})
        for side, s in SIDES:
            death("leg_fore" + side, [(0, zero), (8, (-8, 0, 6 * s)), (18, (-18, 0, 12 * s)),
                                      (30, (-28, 0, 18 * s))])
            death("leg_hind" + side, [(0, zero), (8, (6, 0, -4 * s)), (18, (16, 0, -8 * s)),
                                      (30, (24, 0, -12 * s))])
    elif name == "forge_tyrant":
        # The furnace heart implodes as both fists brace the floor; the left
        # piston-knee buckles and drags the iron torso into a forward collapse.
        death("root", [(0, zero), (8, (-3, 0, 0)), (18, (18, 0, 4)), (30, (50, 0, 8))])
        death("hips", [(0, zero), (8, (0, -5, -4)), (18, (10, -10, -8)), (30, (20, -14, -14))])
        death("chest", [(0, zero), (8, (-8, 0, 4)), (18, (16, 8, -8)), (30, (30, 12, -14))])
        death("head", [(0, zero), (8, (6, 0, 0)), (18, (26, 0, 6)), (30, (44, 0, 10))])
        death("arm_upper.l", [(0, zero), (8, (28, -12, 0)), (18, (46, -18, 12)), (30, (62, -24, 18))])
        death("arm_lower.l", [(0, zero), (8, (14, 0, 0)), (18, (28, 0, 0)), (30, (42, 0, 0))])
        death("arm_upper.r", [(0, zero), (8, (34, 16, 0)), (18, (54, 22, -10)), (30, (68, 28, -16))])
        death("arm_lower.r", [(0, zero), (8, (16, 0, 0)), (18, (32, 0, 0)), (30, (48, 0, 0))])
        death("leg_upper.l", [(0, zero), (8, (-8, 0, 4)), (18, (-22, 0, 10)), (30, (-36, 0, 16))])
        death("leg_lower.l", [(0, zero), (8, (14, 0, 0)), (18, (34, 0, 0)), (30, (58, 0, 0))])
        death("leg_upper.r", [(0, zero), (8, (4, 0, -4)), (18, (10, 0, -8)), (30, (16, 0, -12))])
        death("leg_lower.r", [(0, zero), (8, (8, 0, 0)), (18, (18, 0, 0)), (30, (30, 0, 0))])
        death("core", [(0, zero), (8, (0, 14, 0)), (18, (0, 32, 0)), (30, (0, 54, 0))],
              scales={0: (1.0, 1.0, 1.0), 8: (0.86, 0.86, 0.86),
                      18: (0.62, 0.62, 0.62), 30: (0.34, 0.34, 0.34)})
    elif name == "frost_duchess":
        # One wing snaps across the other, the raven blade leaves her hand and
        # the duchess folds sideways beneath the frosted mantle.
        death("root", [(0, zero), (8, (-4, 0, -5)), (18, (-12, 0, -18)), (30, (-26, 0, -34))])
        death("hips", [(0, zero), (8, (-8, 0, 6)), (18, (-18, 0, 14)), (30, (-24, 0, 20))])
        death("chest", [(0, zero), (8, (8, 0, 8)), (18, (20, 10, 22)), (30, (30, 14, 36))])
        death("head", [(0, zero), (8, (10, 0, -8)), (18, (26, 0, -18)), (30, (38, 0, -28))])
        death("upper_arm.r", [(0, zero), (8, (42, -24, 0)), (18, (72, -10, 12)), (30, (56, 8, 24))])
        death("forearm.r", [(0, zero), (8, (18, 0, 0)), (18, (34, 0, 0)), (30, (52, 0, 0))])
        death("weapon_r", [(0, zero), (8, (-38, 0, 0)), (18, (-110, 0, 0)), (30, (-176, 0, 0))])
        death("upper_arm.l", [(0, zero), (8, (28, 22, 0)), (18, (52, 38, 0)), (30, (70, 46, 0))])
        death("forearm.l", [(0, zero), (8, (-8, 0, 0)), (18, (-22, 0, 0)), (30, (-34, 0, 0))])
        death("wing.l", [(0, zero), (8, (0, -18, -24)), (18, (0, -48, -54)), (30, (0, -76, -72))])
        death("wing.r", [(0, zero), (8, (0, 14, 28)), (18, (0, 32, 54)), (30, (0, 48, 76))])
        death("cape_01", [(0, zero), (8, (12, 0, 4)), (18, (26, 0, 12)), (30, (40, 0, 20))])
        death("cape_02", [(0, zero), (8, (10, 0, 2)), (18, (22, 0, 8)), (30, (36, 0, 16))])
        death("thigh.l", [(0, zero), (8, (-8, 0, 4)), (18, (-20, 0, 10)), (30, (-30, 0, 16))])
        death("thigh.r", [(0, zero), (8, (-4, 0, -4)), (18, (-12, 0, -10)), (30, (-18, 0, -16))])
        death("shin.l", [(0, zero), (8, (12, 0, 0)), (18, (32, 0, 0)), (30, (48, 0, 0))])
        death("shin.r", [(0, zero), (8, (10, 0, 0)), (18, (24, 0, 0)), (30, (38, 0, 0))])
    else:
        # The eclipse halo drops from its orbit while the moonlord arches
        # backward and surrenders his weight to the shattered lunar dais.
        death("root", [(0, zero), (8, (4, 0, 2)), (18, (-20, 0, 10)), (30, (-58, 0, 22))])
        death("hips", [(0, zero), (8, (8, 0, -2)), (18, (16, 0, -6)), (30, (24, 0, -10))])
        death("chest", [(0, zero), (8, (-8, 0, -4)), (18, (18, 0, 8)), (30, (34, 0, 16))])
        death("head", [(0, zero), (8, (-6, 0, -3)), (18, (-14, 0, -8)), (30, (-26, 0, -14))])
        death("upper_arm.l", [(0, zero), (8, (34, 26, 0)), (18, (66, 44, 0)), (30, (92, 58, 0))])
        death("forearm.l", [(0, zero), (8, (-12, 0, 0)), (18, (-28, 0, 0)), (30, (-42, 0, 0))])
        death("upper_arm.r", [(0, zero), (8, (42, -24, 0)), (18, (72, -38, 0)), (30, (94, -48, 0))])
        death("forearm.r", [(0, zero), (8, (16, 0, 0)), (18, (34, 0, 0)), (30, (52, 0, 0))])
        death("weapon_r", [(0, zero), (8, (-24, 0, 0)), (18, (-68, 0, 0)), (30, (-112, 0, 0))])
        death("halo", [(0, zero), (8, (0, 18, 18)), (18, (12, 40, 44)), (30, (26, 64, 72))])
        death("cape_01", [(0, zero), (8, (8, 0, -3)), (18, (20, 0, -8)), (30, (32, 0, -14))])
        death("cape_02", [(0, zero), (8, (6, 0, -2)), (18, (16, 0, -6)), (30, (28, 0, -12))])
        death("thigh.l", [(0, zero), (8, (6, 0, 4)), (18, (18, 0, 8)), (30, (28, 0, 12))])
        death("thigh.r", [(0, zero), (8, (4, 0, -4)), (18, (12, 0, -8)), (30, (20, 0, -12))])
        death("shin.l", [(0, zero), (8, (8, 0, 0)), (18, (22, 0, 0)), (30, (36, 0, 0))])
        death("shin.r", [(0, zero), (8, (8, 0, 0)), (18, (20, 0, 0)), (30, (32, 0, 0))])
