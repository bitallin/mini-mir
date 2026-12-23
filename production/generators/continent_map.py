"""Generate first-continent biome map scenes from compiled layout metadata.

Extends the Nightfall environment kit with city, wild, crypt, mire, forge, frost
and abyss landmarks while keeping one joined mesh per material and a single GLB.
CLI matches map_scene.py:
  blender ... --python production/generators/continent_map.py -- <map.json> <style.json> <out.glb> <report.json>
"""

import json
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))

import map_scene as base

add_box = base.add_box
add_loft = base.add_loft
add_taper = base.add_taper
add_octahedron = base.add_octahedron
add_flat_polygon = base.add_flat_polygon
add_rock = base.add_rock
add_tree = base.add_tree
add_altar = base.add_altar
add_terrace = base.add_terrace
add_banner = base.add_banner
add_signpost = base.add_signpost
add_forge = base.add_forge
add_hearth = base.add_hearth
add_lantern_post = base.add_lantern_post

FLAT_MATERIALS = {
    "Ground", "WarnGround", "Soil", "Cloth", "Flame", "Ember",
    "Water", "Lava", "Mist", "Rune",
}


def add_keep(builder, x, z, radius, height, rng):
    w = min(radius * 1.4, 11.0)
    d = min(radius * 1.5, 12.0)
    h = height * 0.62
    base.add_box(builder, "Stone", (x, h * 0.5, z), (w, h, d))
    base.add_box(builder, "StoneLight", (x, h + 0.25, z), (w + 0.6, 0.5, d + 0.6))
    for sx in (-1, 1):
        for sz in (-1, 1):
            tx = x + sx * (w * 0.5 - 0.4)
            tz = z + sz * (d * 0.5 - 0.4)
            base.add_loft(builder, "Stone", [
                (tx, 0, tz, 1.5, 1.5),
                (tx, height * 0.72, tz, 1.35, 1.35),
                (tx, height * 0.8, tz, 1.6, 1.6),
            ], 8)
            base.add_loft(builder, "Roof", [
                (tx, height * 0.8, tz, 1.7, 1.7),
                (tx, height * 0.97, tz, 0.45, 0.45),
                (tx, height, tz, 0.05, 0.05),
            ], 4, 0.78)
            base.add_octahedron(builder, "Brass", (tx, height + 0.08, tz), 0.16, 0.4)
    base.add_box(builder, "StoneLight", (x, height * 0.72, z), (w * 0.46, height * 0.44, d * 0.46))
    base.add_loft(builder, "Roof", [
        (x, height * 0.94, z, w * 0.32, d * 0.32),
        (x, height * 1.22, z, 0.25, 0.25),
    ], 4, 0.78)
    base.add_loft(builder, "StoneLight", [
        (x, 0, z + d * 0.5 + 0.4, 2.2, 1.4),
        (x, h * 0.72, z + d * 0.5 + 0.4, 1.9, 1.2),
    ], 6)
    base.add_box(builder, "Wood", (x, h * 0.3, z + d * 0.5 + 0.9), (1.6, h * 0.56, 0.25))
    for sx in (-1, 1):
        base.add_box(builder, "Cloth", (x + sx * (w * 0.28), h * 0.75, z + d * 0.5 + 0.12),
                     (1.1, 2.6, 0.08))
        base.add_box(builder, "Brass", (x + sx * (w * 0.28), h * 0.75 + 1.5, z + d * 0.5 + 0.16),
                     (1.25, 0.16, 0.12))


def add_fountain(builder, x, z, radius, rng):
    r = max(radius * 0.85, 1.2)
    base.add_loft(builder, "Stone", [
        (x, 0, z, r + 0.35, r + 0.35),
        (x, 0.45, z, r + 0.25, r + 0.25),
        (x, 0.7, z, r, r),
    ], 12)
    base.add_flat_polygon(builder, "Water", [
        (x + math.cos(i * math.pi / 6) * (r - 0.22),
         z + math.sin(i * math.pi / 6) * (r - 0.22)) for i in range(12)
    ], 0.72)
    base.add_loft(builder, "StoneLight", [
        (x, 0.6, z, 0.75, 0.75),
        (x, 1.2, z, 0.45, 0.45),
        (x, 2.4, z, 0.28, 0.28),
    ], 8)
    base.add_loft(builder, "StoneLight", [
        (x, 2.3, z, 0.62, 0.62),
        (x, 2.55, z, 0.85, 0.85),
        (x, 2.75, z, 0.55, 0.55),
    ], 8)
    base.add_octahedron(builder, "Brass", (x, 3.35, z), 0.32, 1.1)
    base.add_octahedron(builder, "Flame", (x, 4.05, z), 0.18, 0.45)
    for i in range(4):
        a = i * math.pi / 2 + math.pi / 4
        lx, lz = x + math.cos(a) * (r + 0.55), z + math.sin(a) * (r + 0.55)
        base.add_loft(builder, "StoneLight", [(lx, 0, lz, 0.24, 0.24), (lx, 1.4, lz, 0.18, 0.18)], 6)
        base.add_octahedron(builder, "Flame", (lx, 1.62, lz), 0.14, 0.3)


def add_market(builder, x, z, radius, rng):
    for i, (ox, oz, rot) in enumerate(((-1.8, -2.4, 0.1), (2.0, -1.8, -0.12), (-0.4, 2.0, 0.04))):
        sx, sz = x + ox, z + oz
        base.add_box(builder, "Wood", (sx, 0.55, sz), (2.7, 0.3, 1.6), yaw=rot)
        for px in (-1.15, 1.15):
            for pz in (-0.62, 0.62):
                base.add_box(builder, "Wood", (sx + px, 0.3, sz + pz), (0.12, 0.6, 0.12))
        base.add_box(builder, "Cloth", (sx, 2.05, sz), (3.0, 0.16, 2.1), yaw=rot)
        base.add_box(builder, "Cloth", (sx, 1.55, sz - 0.95), (2.8, 0.75, 0.06), yaw=rot)
        for px in (-1.25, 1.25):
            base.add_box(builder, "Wood", (sx + px, 0.95, sz), (0.1, 1.9, 0.1))
        # Goods on the table.
        for k in range(3):
            base.add_octahedron(builder, "Brass" if k % 2 == 0 else "Cloth",
                                (sx - 0.7 + k * 0.65, 0.86, sz + 0.1), 0.18, 0.36)
        base.add_loft(builder, "Wood", [(sx + 1.2, 0, sz + 0.9, 0.38, 0.38),
                                         (sx + 1.2, 0.85, sz + 0.9, 0.32, 0.32)], 8)
        base.add_loft(builder, "Brass", [(sx + 1.2, 0.85, sz + 0.9, 0.34, 0.34),
                                          (sx + 1.2, 0.95, sz + 0.9, 0.3, 0.3)], 8)
    base.add_loft(builder, "Stone", [(x + 3.4, 0, z + 2.2, 1.2, 1.2),
                                      (x + 3.4, 0.9, z + 2.2, 1.05, 1.05)], 8)
    base.add_flat_polygon(builder, "Flame", [
        (x + 3.4 + math.cos(i * math.pi / 5) * 0.32,
         z + 2.2 + math.sin(i * math.pi / 5) * 0.32) for i in range(10)
    ], 1.0)


def add_portal_court(builder, x, z, radius, rng):
    r = radius * 0.82
    base.add_flat_polygon(builder, "Paving", [
        (x + math.cos(i * math.pi / 8) * r,
         z + math.sin(i * math.pi / 8) * r) for i in range(16)
    ], 0.025)
    base.add_flat_polygon(builder, "Rune", [
        (x + math.cos(i * math.pi / 8) * (r * 0.55),
         z + math.sin(i * math.pi / 8) * (r * 0.55)) for i in range(16)
    ], 0.035)
    for i in range(8):
        a = i * math.pi / 4
        px, pz = x + math.cos(a) * (r * 0.95), z + math.sin(a) * (r * 0.95)
        base.add_loft(builder, "Stone", [(px, 0, pz, 0.42, 0.42), (px, 0.75, pz, 0.34, 0.34)], 6)
        base.add_octahedron(builder, "Rune" if i % 2 else "Brass", (px, 1.05, pz), 0.24, 0.55)
    # Central collonade ring.
    for i in range(6):
        a = i * math.pi / 3
        px, pz = x + math.cos(a) * (r * 0.42), z + math.sin(a) * (r * 0.42)
        base.add_loft(builder, "StoneLight", [
            (px, 0, pz, 0.34, 0.34), (px, 1.1, pz, 0.26, 0.26), (px, 1.3, pz, 0.4, 0.4),
        ], 6)
        base.add_octahedron(builder, "Rune", (px, 1.62, pz), 0.2, 0.45)


def add_shrine(builder, x, z, radius, height, rng, glowing="Rune"):
    r = max(radius * 0.9, 1.0)
    for step in range(3):
        base.add_box(builder, "Stone", (x, 0.18 + step * 0.32, z),
                     (r * 2 * (1 - step * 0.16), 0.32, r * 2 * (1 - step * 0.16)))
    h = max(height * 0.55, 1.8)
    for sx in (-1, 1):
        for sz in (-1, 1):
            px, pz = x + sx * r * 0.55, z + sz * r * 0.55
            base.add_loft(builder, "StoneLight", [
                (px, 1.0, pz, 0.24, 0.24), (px, h, pz, 0.2, 0.2),
            ], 6)
    base.add_box(builder, "Stone", (x, h + 0.18, z), (r * 1.45, 0.34, r * 1.45))
    base.add_loft(builder, "StoneLight", [
        (x, h + 0.35, z, 0.75, 0.75), (x, h + 0.75, z, 0.9, 0.9), (x, h + 0.95, z, 0.55, 0.55),
    ], 8)
    base.add_octahedron(builder, glowing, (x, h + 1.35, z), 0.26, 0.62)
    base.add_flat_polygon(builder, glowing, [
        (x + math.cos(i * math.pi / 4) * 0.3, z + math.sin(i * math.pi / 4) * 0.3)
        for i in range(8)
    ], h + 1.15)


def add_mausoleum(builder, x, z, radius, height, rng, material="Stone"):
    w = max(radius * 1.5, 3.2)
    d = max(radius * 1.8, 4.0)
    h = max(height * 0.55, 2.4)
    base.add_box(builder, material, (x, h * 0.5, z), (w, h, d))
    base.add_box(builder, "StoneLight", (x, h + 0.25, z), (w + 0.7, 0.5, d + 0.7))
    base.add_loft(builder, "Roof", [
        (x, h + 0.5, z, w * 0.62, d * 0.62),
        (x, h + height * 0.58, z, 0.2, 0.2),
    ], 4, 0.785)
    for sx in (-1, 1):
        px = x + sx * w * 0.24
        base.add_loft(builder, "StoneLight", [
            (px, 0.0, z + d * 0.5 + 0.35, 0.36, 0.36),
            (px, h * 0.92, z + d * 0.5 + 0.35, 0.3, 0.3),
        ], 6)
        base.add_box(builder, material, (px, h * 0.92, z + d * 0.5 + 0.35), (0.8, 0.28, 0.8))
    base.add_box(builder, "DeepStone", (x, h * 0.36, z + d * 0.5 + 0.04), (1.5, h * 0.7, 0.12))
    base.add_octahedron(builder, "Bone", (x, h + 0.95, z), 0.32, 0.55)
    for sx in (-1, 1):
        base.add_taper(builder, "Bone", [(x + sx * 0.16, h + 0.85, z), (x + sx * 0.42, h + 0.8, z + 0.28)],
                       [0.08, 0.03], 5)


def add_shipwreck(builder, x, z, radius, height, rng, yaw=0.35):
    c, s = math.cos(yaw), math.sin(yaw)
    def wp(lx, lz, y):
        return (x + lx * c + lz * s, y, z - lx * s + lz * c)
    length = radius * 1.8
    for i in range(6):
        t = (i / 5.0) * 2.0 - 1.0
        half = math.sqrt(max(0.08, 1.0 - t * t)) * radius * 0.52
        cx = t * length * 0.72
        for side in (-1, 1):
            p0 = wp(cx - 0.35, side * half * 0.75, 0.0 + rng.uniform(-0.1, 0.1))
            p1 = wp(cx - 0.15, side * half, 0.9)
            p2 = wp(cx + 0.2, side * half * 0.92, 1.05)
            p3 = wp(cx + 0.45, side * half * 0.78, 0.4)
            base.add_taper(builder, "Wood", [p0, p1, p2, p3], [0.22, 0.2, 0.16, 0.07], 5)
        base.add_taper(builder, "Wood", [
            wp(cx, -half * 0.8, 0.6), wp(cx, half * 0.8, 0.65),
        ], [0.1, 0.1], 4)
    mast_x = 0.0
    base.add_taper(builder, "Wood", [
        wp(mast_x, 0.0, 0.3), wp(mast_x + 0.25, 0.1, height * 0.9),
    ], [0.28, 0.14], 6)
    base.add_box(builder, "Cloth", wp(mast_x + 0.1, 0.0, height * 0.62), (0.16, height * 0.45, radius * 0.9), yaw=yaw)
    base.add_taper(builder, "Wood", [
        wp(mast_x + 0.1, 0.0, height * 0.78), wp(mast_x - 0.9, 0.15, height * 0.84),
    ], [0.15, 0.08], 5)
    base.add_taper(builder, "Brass", [
        wp(-length * 0.55, 0.0, 0.6), wp(-length * 0.7, 0.0, 0.35),
    ], [0.16, 0.06], 6)


def add_furnace(builder, x, z, radius, height, rng, material="DarkStone", glowing="Ember"):
    w = max(radius * 1.35, 2.4)
    base.add_loft(builder, material, [
        (x, 0.0, z, w * 0.72, w * 0.72),
        (x, height * 0.5, z, w * 0.56, w * 0.56),
        (x, height * 0.68, z, w * 0.48, w * 0.48),
    ], 8)
    base.add_loft(builder, "Stone", [
        (x, height * 0.68, z, w * 0.62, w * 0.62),
        (x, height * 0.82, z, w * 0.54, w * 0.54),
    ], 8)
    base.add_loft(builder, "Stone", [
        (x + w * 0.25, height * 0.8, z - w * 0.2, 0.72, 0.72),
        (x + w * 0.25, height * 1.2, z - w * 0.2, 0.46, 0.46),
        (x + w * 0.25, height * 1.28, z - w * 0.2, 0.6, 0.6),
    ], 6)
    base.add_box(builder, glowing, (x, height * 0.28, z + w * 0.58), (w * 0.56, height * 0.34, 0.22))
    base.add_box(builder, "Brass", (x, height * 0.5, z + w * 0.62), (w * 0.72, 0.2, 0.16))
    base.add_flat_polygon(builder, glowing, [
        (x + math.cos(i * math.pi / 4) * w * 0.35, z + math.sin(i * math.pi / 4) * w * 0.35)
        for i in range(8)
    ], 0.04)
    for sx in (-1, 1):
        base.add_box(builder, "StoneLight", (x + sx * w * 0.55, height * 0.82, z - w * 0.1),
                     (0.75, 0.3, 1.1))
    base.add_loft(builder, "Ember", [
        (x + w * 0.25, height * 1.28, z - w * 0.2, 0.22, 0.22),
        (x + w * 0.3, height * 1.52, z - w * 0.22, 0.05, 0.05),
    ], 5, rng=rng, irregular=0.22)


def add_ice_spire(builder, x, z, height, rng, radius=1.0, material="Ice"):
    spikes = 5
    for i in range(spikes):
        a = i * math.tau / spikes + rng.uniform(-0.3, 0.3)
        r = 0.0 if i == 0 else radius * rng.uniform(0.35, 0.65)
        px, pz = x + math.cos(a) * r, z + math.sin(a) * r
        h = height * (1.0 if i == 0 else rng.uniform(0.45, 0.8))
        base.add_loft(builder, material, [
            (px, 0.0, pz, radius * 0.32, radius * 0.32),
            (px, h * 0.45, pz, radius * 0.22, radius * 0.22),
            (px, h, pz, 0.03, 0.03),
        ], 5, phase=a)
    base.add_octahedron(builder, "IceLight", (x, height * 0.58, z), radius * 0.2, height * 0.22)


def add_obelisk(builder, x, z, height, rng, material="Stone", glowing="Rune"):
    base.add_box(builder, "Stone", (x, 0.25, z), (1.4, 0.5, 1.4))
    base.add_loft(builder, material, [
        (x, 0.5, z, 0.55, 0.55),
        (x, height * 0.82, z, 0.32, 0.32),
        (x, height, z, 0.04, 0.04),
    ], 4, 0.785)
    for i in range(3):
        y = height * (0.3 + i * 0.18)
        base.add_box(builder, glowing, (x, y, z + 0.33 - i * 0.04), (0.26, 0.1, 0.04))
        base.add_box(builder, glowing, (x + 0.33 - i * 0.04, y, z), (0.04, 0.1, 0.26))


def add_crystal_cluster(builder, x, z, height, rng, material="Crystal", glowing="Star"):
    for i in range(4):
        a = i * math.tau / 4 + rng.uniform(-0.5, 0.5)
        r = 0.0 if i == 0 else rng.uniform(0.3, 0.7) * max(height * 0.3, 0.6)
        px, pz = x + math.cos(a) * r, z + math.sin(a) * r
        h = height * (1.0 if i == 0 else rng.uniform(0.4, 0.72))
        tilt = 0.0 if i == 0 else rng.uniform(0.12, 0.35)
        tx, tz = px + math.cos(a) * tilt * h, pz + math.sin(a) * tilt * h
        base.add_loft(builder, material, [
            (px, 0.0, pz, h * 0.16, h * 0.16),
            (px + (tx - px) * 0.5, h * 0.6, pz + (tz - pz) * 0.5, h * 0.12, h * 0.12),
            (tx, h, tz, 0.02, 0.02),
        ], 5, phase=a)
    base.add_octahedron(builder, glowing, (x, height * 0.65, z), max(height * 0.16, 0.14), height * 0.25)


def add_moongate(builder, x, z, radius, height, rng, yaw=0.0):
    base.add_loft(builder, "Stone", [
        (x, 0.0, z, radius * 0.75, radius * 0.45),
        (x, 0.35, z, radius * 0.68, radius * 0.38),
    ], 10)
    c, s = math.cos(yaw), math.sin(yaw)
    arch_r = max(radius * 0.72, 1.4)
    for i in range(9):
        a = math.pi * i / 8
        lx = math.cos(a) * arch_r
        ly = math.sin(a) * arch_r
        px, py, pz = x + lx * c, ly + 0.45, z - lx * s
        size = 0.42 if i % 2 else 0.58
        base.add_loft(builder, "StoneLight" if i % 2 else "Stone", [
            (px, py - arch_r * 0.08 * math.sin(a), pz, size, size * 0.7),
            (px, py + arch_r * 0.08 * math.sin(a), pz, size * 0.8, size * 0.55),
        ], 4, 0.785)
        if i in (2, 4, 6):
            base.add_octahedron(builder, "Rune", (px, py + 0.4, pz), 0.17, 0.36)
    base.add_loft(builder, "Rune", [
        (x, 0.4, z, arch_r * 0.78, arch_r * 0.78),
        (x, height * 0.62, z, arch_r * 0.55, arch_r * 0.55),
        (x, height * 0.78, z, arch_r * 0.3, arch_r * 0.3),
    ], 8)
    for sx in (-1, 1):
        px, pz = x + sx * radius * 0.62 * c, z - sx * radius * 0.62 * s
        base.add_loft(builder, "Stone", [(px, 0, pz, 0.45, 0.45), (px, height * 0.52, pz, 0.3, 0.3)], 6)
        base.add_octahedron(builder, "Flame", (px, height * 0.58, pz), 0.15, 0.38)


def add_dead_tree(builder, x, z, height, rng, leaf_material=None):
    lean_x, lean_z = rng.uniform(-0.35, 0.35), rng.uniform(-0.35, 0.35)
    r = max(0.16, height * 0.055)
    base.add_taper(builder, "Wood", [
        (x, 0.0, z), (x + lean_x * 0.35, height * 0.45, z + lean_z * 0.35),
        (x + lean_x, height * 0.82, z + lean_z),
    ], [r, r * 0.66, r * 0.28], 6)
    for i in range(4):
        ang = rng.uniform(0, math.tau)
        base_y = height * rng.uniform(0.4, 0.74)
        length = height * rng.uniform(0.22, 0.4)
        sx = x + lean_x * (base_y / height)
        sz = z + lean_z * (base_y / height)
        tip = (sx + math.cos(ang) * length, base_y + length * 0.55, sz + math.sin(ang) * length)
        base.add_taper(builder, "Wood", [(sx, base_y, sz), tip], [r * 0.34, 0.035], 5)
        if leaf_material and i % 2 == 0:
            base.add_octahedron(builder, leaf_material, (tip[0], tip[1] + 0.1, tip[2]),
                                max(0.3, length * 0.2), max(0.35, length * 0.26))


def add_mangrove(builder, x, z, height, rng):
    for i in range(4):
        ang = i * math.tau / 4 + rng.uniform(-0.4, 0.4)
        base.add_taper(builder, "Root", [
            (x + math.cos(ang) * height * 0.28, 0.0, z + math.sin(ang) * height * 0.28),
            (x + math.cos(ang) * 0.16, height * 0.34, z + math.sin(ang) * 0.16),
        ], [0.12, 0.07], 5)
    base.add_taper(builder, "Wood", [
        (x, 0.1, z), (x + rng.uniform(-0.2, 0.2), height * 0.6, z + rng.uniform(-0.2, 0.2)),
        (x + rng.uniform(-0.3, 0.3), height * 0.86, z + rng.uniform(-0.3, 0.3)),
    ], [0.24, 0.17, 0.09], 6)
    cam = "Moss" if rng.random() < 0.6 else "OrchardLeaf"
    for i in range(3):
        ox, oz = rng.uniform(-0.7, 0.7), rng.uniform(-0.7, 0.7)
        base.add_loft(builder, cam, [
            (x + ox, height * (0.66 + i * 0.08), z + oz, 1.05 - i * 0.22, 1.0 - i * 0.2),
            (x + ox, height * (0.88 + i * 0.06), z + oz, 0.38, 0.34),
            (x + ox, height * (0.98 + i * 0.02), z + oz, 0.05, 0.05),
        ], 7, 0.4 * i + rng.uniform(-0.2, 0.2), 0.18, rng)


def add_reed_clump(builder, x, z, height, rng):
    for i in range(5):
        ang = i * 1.3 + rng.uniform(-0.2, 0.2)
        r = rng.uniform(0.15, 0.55)
        px, pz = x + math.cos(ang) * r, z + math.sin(ang) * r
        h = height * rng.uniform(0.65, 1.1)
        base.add_taper(builder, "Reed", [
            (px, 0.0, pz), (px + rng.uniform(-0.2, 0.2), h * 0.5, pz + rng.uniform(-0.2, 0.2)),
            (px + rng.uniform(-0.4, 0.4), h, pz + rng.uniform(-0.4, 0.4)),
        ], [0.06, 0.04, 0.015], 4)
    if rng.random() < 0.45:
        base.add_loft(builder, "Mushroom", [
            (x + rng.uniform(-0.3, 0.3), 0.0, z + rng.uniform(-0.3, 0.3), 0.09, 0.09),
            (x + rng.uniform(-0.3, 0.3), height * 0.32, z + rng.uniform(-0.3, 0.3), 0.24, 0.24),
            (x + rng.uniform(-0.3, 0.3), height * 0.4, z + rng.uniform(-0.3, 0.3), 0.04, 0.04),
        ], 7)


def add_forge_spire(builder, x, z, height, rng):
    add_rock(builder, x, z, height, rng)
    px = x + rng.uniform(-0.3, 0.3)
    pz = z + rng.uniform(-0.3, 0.3)
    base.add_loft(builder, "Ember", [
        (px, 0.05, pz, height * 0.12, height * 0.08),
        (px, height * 0.42, pz, height * 0.06, height * 0.05),
        (px, height * 0.62, pz, 0.02, 0.02),
    ], 4)


def add_crystal_tree(builder, x, z, height, rng):
    for i in range(3):
        ang = i * 2.1 + rng.uniform(-0.4, 0.4)
        r = 0.0 if i == 0 else 0.35
        px, pz = x + math.cos(ang) * r, z + math.sin(ang) * r
        h = height * (1.0 if i == 0 else 0.62)
        base.add_loft(builder, "CrystalDark", [
            (px, 0.0, pz, h * 0.12, h * 0.12),
            (px, h * 0.6, pz, h * 0.09, h * 0.09),
            (px + math.cos(ang) * h * 0.14, h, pz + math.sin(ang) * h * 0.14, 0.02, 0.02),
        ], 5, phase=ang)


def add_tombstone(builder, x, z, rng, yaw=None):
    yaw = rng.uniform(-0.35, 0.35) if yaw is None else yaw
    h = rng.uniform(0.65, 1.15)
    base.add_box(builder, "Stone" if rng.random() < 0.6 else "StoneLight", (x, h * 0.5, z),
                 (0.62, h, 0.16), yaw=yaw)
    base.add_box(builder, "StoneLight", (x, h * 0.85, z), (0.5, 0.16, 0.22), yaw=yaw)
    if rng.random() < 0.4:
        base.add_octahedron(builder, "Bone", (x, h + 0.15, z), 0.12, 0.24)


def add_bone_cluster(builder, x, z, rng, scale=1.0):
    for i in range(4):
        ang = i * 1.5 + rng.uniform(-0.4, 0.4)
        length = rng.uniform(0.7, 1.3) * scale
        px, pz = x + rng.uniform(-0.5, 0.5) * scale, z + rng.uniform(-0.5, 0.5) * scale
        base.add_taper(builder, "Bone", [
            (px, 0.08, pz),
            (px + math.cos(ang) * length, 0.25 + rng.uniform(0, 0.4) * scale, pz + math.sin(ang) * length),
        ], [0.1 * scale, 0.04 * scale], 5)
    base.add_octahedron(builder, "Bone", (x, 0.38 * scale, z), 0.26 * scale, 0.46 * scale)
    base.add_box(builder, "BoneDark", (x, 0.18 * scale, z + 0.28 * scale), (0.22 * scale, 0.16 * scale, 0.18 * scale))


def add_biome_tree(builder, biome, x, z, height, style, rng):
    if biome == "mire":
        add_mangrove(builder, x, z, height, rng)
    elif biome in ("crypt", "abyss", "forge"):
        add_dead_tree(builder, x, z, height, rng, "CrystalDark" if biome == "abyss" else None)
    elif biome == "wild":
        if rng.random() < 0.35:
            add_dead_tree(builder, x, z, height, rng, "Moss")
        else:
            base.add_tree(builder, x, z, height, style, rng)
    else:
        base.add_tree(builder, x, z, height, style, rng)


def add_biome_rock(builder, biome, x, z, height, rng):
    if biome == "forge":
        add_forge_spire(builder, x, z, height, rng)
    elif biome == "frost":
        add_ice_spire(builder, x, z, height, rng, radius=max(0.5, height * 0.32))
    elif biome == "abyss":
        add_crystal_cluster(builder, x, z, height, rng)
    elif biome == "mire":
        add_rock(builder, x, z, height * 0.6, rng)
        base.add_flat_polygon(builder, "Water", [
            (x + math.cos(i * math.pi / 4) * (height * 0.6 + 0.6),
             z + math.sin(i * math.pi / 4) * (height * 0.6 + 0.6)) for i in range(8)
        ], 0.04)
    else:
        add_rock(builder, x, z, height, rng)


def add_arena_ring_continent(builder, arena, entry_angle=math.pi):
    cx, cz = arena["center_xz"]
    half_x, half_z = arena["size_m"][0] * 0.5, arena["size_m"][1] * 0.5
    inner, outer = 8.4, 9.3
    segments = 28
    for index in range(segments):
        a0 = math.tau * index / segments
        a1 = math.tau * (index + 1) / segments - 0.018
        mid = (a0 + a1) * 0.5
        delta = abs((mid - entry_angle + math.pi) % math.tau - math.pi)
        if delta < 0.38:
            continue
        vertices = []
        for radius in (inner, outer):
            vertices.append((cx + math.cos(a0) * radius, 0.025, cz + math.sin(a0) * radius))
            vertices.append((cx + math.cos(a1) * radius, 0.025, cz + math.sin(a1) * radius))
        builder.add("WarnGround", vertices, [(0, 1, 3, 2)])
    for dx, dz in ((-1, -1), (-1, 1), (1, -1), (1, 1)):
        px = cx + dx * (half_x - 0.4)
        pz = cz + dz * (half_z - 0.4)
        base.add_loft(builder, "Stone", [
            (px, 0, pz, 0.5, 0.5), (px, 0.6, pz, 0.4, 0.4), (px, 0.95, pz, 0.48, 0.48),
        ], 8)
        base.add_box(builder, "Brass", (px, 1.06, pz), (0.78, 0.16, 0.78), yaw=math.pi * 0.25)
        base.add_octahedron(builder, "Flame", (px, 1.3, pz), 0.22, 0.42)


def add_tent(builder, x, z, radius, height, rng, yaw=0.0):
    w = max(radius * 1.6, 2.4)
    d = max(radius * 1.3, 2.0)
    c, s = math.cos(yaw), math.sin(yaw)
    apex = (x, height, z)
    corners = [
        (x + (-w * 0.5) * c + (-d * 0.5) * s, 0.0, z - (-w * 0.5) * s + (-d * 0.5) * c),
        (x + (w * 0.5) * c + (-d * 0.5) * s, 0.0, z - (w * 0.5) * s + (-d * 0.5) * c),
        (x + (w * 0.5) * c + (d * 0.5) * s, 0.0, z - (w * 0.5) * s + (d * 0.5) * c),
        (x + (-w * 0.5) * c + (d * 0.5) * s, 0.0, z - (-w * 0.5) * s + (d * 0.5) * c),
    ]
    verts = [apex] + corners
    builder.add("Cloth", verts, [(0, 1, 2), (0, 2, 3), (0, 3, 4), (0, 4, 1)])
    base.add_taper(builder, "Wood", [(x, 0.0, z), (x, height + 0.25, z)], [0.09, 0.05], 5)
    base.add_box(builder, "Cloth", (x, 0.55, z + d * 0.5 * c), (0.9, 1.1, 0.05), yaw=yaw)


def add_watchtower(builder, x, z, height, rng):
    base.add_loft(builder, "Stone", [
        (x, 0.0, z, 1.5, 1.5), (x, 1.1, z, 1.25, 1.25),
    ], 8)
    h = height * 0.72
    base.add_loft(builder, "StoneLight", [
        (x, 1.0, z, 1.0, 1.0), (x, h, z, 0.78, 0.78),
    ], 8)
    base.add_loft(builder, "Wood", [
        (x, h, z, 1.5, 1.5), (x, h + 0.22, z, 1.55, 1.55),
    ], 8)
    for sx in (-1, 1):
        for sz in (-1, 1):
            px, pz = x + sx * 1.15, z + sz * 1.15
            base.add_loft(builder, "Wood", [(px, h + 0.2, pz, 0.14, 0.14), (px, h + 1.15, pz, 0.11, 0.11)], 5)
    base.add_loft(builder, "Roof", [
        (x, h + 1.2, z, 1.75, 1.75),
        (x, height, z, 0.12, 0.12),
    ], 4, 0.785)
    base.add_octahedron(builder, "Flame", (x, h + 0.75, z), 0.24, 0.48)
    base.add_banner(builder, x, z + 1.3) if False else None
    base.add_box(builder, "Cloth", (x + 1.35, h * 0.55, z), (0.06, 1.9, 0.9))
    base.add_box(builder, "Brass", (x + 1.35, h * 0.55 + 0.9, z), (0.1, 0.16, 1.0))


def add_lava_vent(builder, x, z, radius, rng):
    base.add_flat_polygon(builder, "Lava", [
        (x + math.cos(i * math.pi / 7) * (radius * rng.uniform(0.72, 1.0)),
         z + math.sin(i * math.pi / 7) * (radius * rng.uniform(0.72, 1.0))) for i in range(14)
    ], 0.027)
    for i in range(5):
        a = i * math.tau / 5 + rng.uniform(-0.3, 0.3)
        px, pz = x + math.cos(a) * radius * 0.95, z + math.sin(a) * radius * 0.95
        add_rock(builder, px, pz, radius * rng.uniform(0.35, 0.65), rng)
        base.add_octahedron(builder, "Ember", (px, 0.18, pz), 0.16, 0.34)


def add_ruin_cluster_piece(builder, x, z, rng):
    if rng.random() < 0.55:
        h = rng.uniform(1.3, 2.7)
        base.add_loft(builder, "Stone", [
            (x, 0.0, z, 0.42, 0.42), (x, h * 0.82, z, 0.35, 0.35), (x, h, z, 0.44, 0.44),
        ], 6)
        if rng.random() < 0.5:
            base.add_box(builder, "StoneLight", (x, h + 0.16, z), (0.95, 0.24, 0.95), yaw=rng.uniform(0, 1.5))
    else:
        base.add_box(builder, "Stone", (x, 0.35, z), (rng.uniform(1.0, 1.8), 0.7, 0.4), yaw=rng.uniform(0, 3.1))


def add_camp_props(builder, layout, style, rng):
    polygon = layout["safe_zone"]["polygon_xz"]
    min_x = min(p[0] for p in polygon)
    max_x = max(p[0] for p in polygon)
    min_z = min(p[1] for p in polygon)
    max_z = max(p[1] for p in polygon)
    inset = 1.4
    for px, pz in ((min_x + inset, min_z + inset), (max_x - inset, min_z + inset),
                   (min_x + inset, max_z - inset), (max_x - inset, max_z - inset)):
        base.add_lantern_post(builder, px, pz, 1.9)


def build_scene(layout, style):
    rng = random.Random(style["seed"])
    builder = base.SceneBuilder(style["palette"])
    builder.ground_colors = None
    base.add_ground(builder, layout, style)
    base.add_camp_paving(builder, layout, style)
    biome = style.get("biome", "wild")
    landmarks_by_kind = {}
    for landmark in layout["landmarks"]:
        landmarks_by_kind.setdefault(landmark["kind"], []).append(landmark)
        if landmark["kind"] == "gate":
            continue
        x, z = landmark["position_xz"]
        radius = landmark["radius_m"]
        height = landmark["height_m"]
        kind = landmark["kind"]
        if kind == "keep":
            add_keep(builder, x, z, radius, height, rng)
        elif kind == "fountain":
            add_fountain(builder, x, z, radius, rng)
        elif kind == "market":
            add_market(builder, x, z, radius, rng)
        elif kind == "portal_court":
            add_portal_court(builder, x, z, radius, rng)
        elif kind == "shrine":
            add_shrine(builder, x, z, radius, height, rng,
                       "Rune" if biome in ("abyss", "frost") else "Flame")
        elif kind == "mausoleum" or kind == "crypt":
            add_mausoleum(builder, x, z, radius, height, rng, "Stone" if biome != "abyss" else "DeepStone")
        elif kind == "shipwreck":
            add_shipwreck(builder, x, z, radius, height, rng)
        elif kind == "furnace":
            add_furnace(builder, x, z, radius, height, rng)
        elif kind == "ice_spire":
            add_ice_spire(builder, x, z, height, rng, radius=max(0.7, radius * 0.55))
        elif kind == "obelisk":
            add_obelisk(builder, x, z, height, rng)
        elif kind == "crystal":
            for i in range(3):
                a = i * math.tau / 3 + rng.uniform(-0.4, 0.4)
                add_crystal_cluster(builder, x + math.cos(a) * radius * 0.45,
                                    z + math.sin(a) * radius * 0.45, height * rng.uniform(0.6, 1.0), rng)
        elif kind == "moongate":
            add_moongate(builder, x, z, radius, height, rng)
        elif kind == "tree_giant":
            base.add_tree(builder, x, z, height, style, rng)
            for i in range(5):
                a = i * math.tau / 5
                base.add_taper(builder, "Root", [
                    (x + math.cos(a) * radius * 0.3, 0.1, z + math.sin(a) * radius * 0.3),
                    (x + math.cos(a) * radius * 0.95, 0.05, z + math.sin(a) * radius * 0.95),
                ], [0.32, 0.08], 5)
        elif kind == "watchtower":
            add_watchtower(builder, x, z, height, rng)
        elif kind == "lava_vent":
            add_lava_vent(builder, x, z, radius, rng)
        elif kind == "bone_pile":
            for i in range(3):
                add_bone_cluster(builder, x + rng.uniform(-radius * 0.5, radius * 0.5),
                                 z + rng.uniform(-radius * 0.5, radius * 0.5), rng, 1.1)
        elif kind == "altar":
            base.add_altar(builder, x, z, radius, height, rng)
        elif kind == "tent":
            add_tent(builder, x, z, radius, height, rng)
        elif kind == "terrace":
            base.add_terrace(builder, x, z, radius, height, rng)
        elif kind == "banner":
            base.add_banner(builder, x, z)
        elif kind == "signpost":
            base.add_signpost(builder, x, z, rng)
        elif kind == "anvil":
            base.add_forge(builder, x, z)
        elif kind == "hearth":
            base.add_hearth(builder, x, z, rng)
    add_camp_props(builder, layout, style, rng)
    for blocker in layout["blockers"]:
        if blocker["id"] in ("block.fountain", "block.market_stalls", "block.keep"):
            continue
        x, z = blocker["center_xz"]
        if blocker["kind"] == "circle":
            r = blocker["radius_m"]
            h = blocker["height_m"]
            if biome == "mire":
                base.add_loft(builder, "Rock", [(x, 0, z, r, r * 0.9), (x, h, z, r * 0.4, r * 0.35)], 7, rng=rng, irregular=0.15)
            elif biome == "frost":
                add_ice_spire(builder, x, z, max(h, 1.2), rng, radius=r)
            elif biome == "abyss":
                add_crystal_cluster(builder, x, z, max(h, 1.2), rng)
            elif biome == "forge":
                add_forge_spire(builder, x, z, max(h, 1.0), rng)
            elif biome == "crypt":
                add_bone_cluster(builder, x, z, rng, max(0.8, r * 0.45))
            else:
                add_rock(builder, x, z, max(h, 1.0), rng)
        else:
            sx, sz = blocker["size_xz"]
            h = blocker["height_m"]
            mat = "DeepStone" if biome == "abyss" else ("Stone" if biome in ("city", "crypt") else "Rock")
            base.add_box(builder, mat, (x, h * 0.5, z), (sx, h, sz))
    if layout.get("boss_arena"):
        add_arena_ring_continent(builder, layout["boss_arena"], math.pi)
    placed = []
    for occluder in sorted(layout["occluders"], key=lambda entry: entry["id"]):
        kind = occluder["kind"]
        if kind == "gate":
            continue
        if kind in ("signpost", "banner"):
            continue
        if kind == "tree_cluster":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.9, placed):
                add_biome_tree(builder, biome, px, pz, occluder["height_m"] * rng.uniform(0.9, 1.05), style, rng)
        elif kind == "rock_cluster":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.7, placed):
                add_biome_rock(builder, biome, px, pz, occluder["height_m"] * rng.uniform(0.75, 1.05), rng)
        elif kind == "crystal_cluster":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.8, placed):
                add_crystal_cluster(builder, px, pz, occluder["height_m"] * rng.uniform(0.65, 1.0), rng)
        elif kind == "ice_cluster":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.8, placed):
                add_ice_spire(builder, px, pz, occluder["height_m"] * rng.uniform(0.7, 1.05), rng, radius=1.0)
        elif kind == "reed_cluster":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.5, placed):
                add_reed_clump(builder, px, pz, occluder["height_m"] * rng.uniform(0.75, 1.0), rng)
        elif kind == "ruin_cluster":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.8, placed):
                add_ruin_cluster_piece(builder, px, pz, rng)
        elif kind == "lava_rock":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.8, placed):
                add_forge_spire(builder, px, pz, occluder["height_m"] * rng.uniform(0.7, 1.0), rng)
        elif kind == "bone_cluster":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.6, placed):
                add_bone_cluster(builder, px, pz, rng, 1.15)
        elif kind == "moor_tree":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.9, placed):
                add_mangrove(builder, px, pz, occluder["height_m"] * rng.uniform(0.9, 1.05), rng)
        elif kind == "stall_cluster":
            for px, pz in base.scatter_cluster(layout, occluder, rng, 0.8, placed):
                add_tent(builder, px, pz, 1.0, 1.8, rng, rng.uniform(0, math.pi))
    # Ambient scatter outside walkable ground keeps the continent readable but populated.
    ambient_rng = random.Random(style["seed"] + 91)
    target = {"city": 10, "wild": 54, "crypt": 26, "mire": 26, "forge": 24, "frost": 26, "abyss": 26}.get(biome, 24)
    bounds_x, bounds_z = layout["bounds_m"]
    added = 0
    attempts = 0
    while added < target and attempts < target * 60:
        attempts += 1
        x = ambient_rng.uniform(-bounds_x * 0.5 + 1.5, bounds_x * 0.5 - 1.5)
        z = ambient_rng.uniform(-bounds_z * 0.5 + 1.5, bounds_z * 0.5 - 1.5)
        if not base.valid_scatter_position(layout, x, z, 1.15):
            continue
        if any(math.hypot(x - ox, z - oz) < 1.1 for ox, oz in placed):
            continue
        placed.append((x, z))
        roll = ambient_rng.random()
        if biome == "crypt":
            if roll < 0.45:
                add_tombstone(builder, x, z, ambient_rng)
            elif roll < 0.72:
                add_dead_tree(builder, x, z, ambient_rng.uniform(2.2, 3.8), ambient_rng)
            elif roll < 0.88:
                add_bone_cluster(builder, x, z, ambient_rng, 0.9)
            else:
                add_ruin_cluster_piece(builder, x, z, ambient_rng)
        elif biome == "mire":
            if roll < 0.35:
                add_reed_clump(builder, x, z, ambient_rng.uniform(1.0, 1.6), ambient_rng)
            elif roll < 0.62:
                add_mangrove(builder, x, z, ambient_rng.uniform(2.4, 4.0), ambient_rng)
            elif roll < 0.82:
                add_rock(builder, x, z, ambient_rng.uniform(0.5, 1.0), ambient_rng)
            else:
                base.add_flat_polygon(builder, "Water", [
                    (x + math.cos(i * math.pi / 6) * ambient_rng.uniform(1.1, 1.6),
                     z + math.sin(i * math.pi / 6) * ambient_rng.uniform(0.9, 1.4)) for i in range(12)
                ], 0.032)
        elif biome == "forge":
            if roll < 0.48:
                add_forge_spire(builder, x, z, ambient_rng.uniform(1.2, 2.6), ambient_rng)
            elif roll < 0.76:
                add_rock(builder, x, z, ambient_rng.uniform(0.7, 1.4), ambient_rng)
            else:
                add_ruin_cluster_piece(builder, x, z, ambient_rng)
        elif biome == "frost":
            if roll < 0.4:
                base.add_tree(builder, x, z, ambient_rng.uniform(2.6, 4.2), style, ambient_rng)
            elif roll < 0.72:
                add_ice_spire(builder, x, z, ambient_rng.uniform(1.2, 2.8), ambient_rng, radius=0.9)
            else:
                add_rock(builder, x, z, ambient_rng.uniform(0.6, 1.2), ambient_rng)
        elif biome == "abyss":
            if roll < 0.44:
                add_crystal_cluster(builder, x, z, ambient_rng.uniform(1.4, 2.8), ambient_rng)
            elif roll < 0.68:
                add_obelisk(builder, x, z, ambient_rng.uniform(2.0, 3.4), ambient_rng, "DeepStone", "Rune")
            elif roll < 0.84:
                add_crystal_tree(builder, x, z, ambient_rng.uniform(2.2, 3.4), ambient_rng)
            else:
                add_rock(builder, x, z, ambient_rng.uniform(0.6, 1.2), ambient_rng)
        elif biome == "wild":
            region_roll = x / (bounds_x * 0.5)
            if region_roll < -0.55:
                base.add_tree(builder, x, z, ambient_rng.uniform(2.8, 4.4), style, ambient_rng)
            elif region_roll < 0.05:
                if roll < 0.5:
                    add_mangrove(builder, x, z, ambient_rng.uniform(2.4, 3.8), ambient_rng)
                else:
                    add_reed_clump(builder, x, z, ambient_rng.uniform(1.0, 1.6), ambient_rng)
            elif region_roll < 0.35:
                add_forge_spire(builder, x, z, ambient_rng.uniform(1.0, 2.2), ambient_rng)
            elif region_roll < 0.62:
                add_ice_spire(builder, x, z, ambient_rng.uniform(1.2, 2.6), ambient_rng, radius=0.85)
            else:
                add_crystal_cluster(builder, x, z, ambient_rng.uniform(1.2, 2.4), ambient_rng)
        else:
            if roll < 0.6:
                base.add_tree(builder, x, z, ambient_rng.uniform(2.8, 4.2), style, ambient_rng)
            elif roll < 0.8:
                add_rock(builder, x, z, ambient_rng.uniform(0.5, 1.0), ambient_rng)
            else:
                add_tombstone(builder, x, z, ambient_rng)
        added += 1
    return builder


def export_scene(builder, style, glb_path, report_path):
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    report_meshes = {}
    for material_name in sorted(builder.parts):
        part = builder.parts[material_name]
        mesh = bpy.data.meshes.new("Map_" + material_name)
        vertices = [base.godot_to_blender(vertex) for vertex in part["vertices"]]
        mesh.from_pydata(vertices, [], part["faces"])
        mesh.update()
        if material_name not in FLAT_MATERIALS:
            bm = bmesh.new()
            bm.from_mesh(mesh)
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
            bm.to_mesh(mesh)
            bm.free()
            mesh.update()
        if material_name == "Ground":
            color_attribute = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="POINT")
            for index, color in enumerate(builder.ground_colors):
                color_attribute.data[index].color = color
        obj = bpy.data.objects.new("Map_" + material_name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj.data.materials.append(base.make_material(material_name, style["palette"]))
        report_meshes[material_name] = {
            "object": obj.name,
            "vertices": len(mesh.vertices),
            "triangles": sum(len(face) - 2 for face in part["faces"]),
        }
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action="SELECT")
    result = bpy.ops.export_scene.gltf(
        filepath=str(glb_path), export_format="GLB", export_yup=True, use_selection=True,
        export_vertex_color="ACTIVE", export_cameras=False, export_lights=False,
        export_animations=False, export_skins=False, export_apply=False)
    if result != {"FINISHED"}:
        raise RuntimeError(f"GLB export did not finish: {result}")
    bounds = builder.bounds()
    report = {
        "id": style["id"],
        "map": style["map_source"],
        "generator": style["generator"],
        "seed": style["seed"],
        "glb": glb_path.name,
        "bytes": glb_path.stat().st_size,
        "triangles": builder.triangles(),
        "vertices": sum(len(part["vertices"]) for part in builder.parts.values()),
        "materials": sorted(builder.parts),
        "meshes": report_meshes,
        "bounds_m": {
            "min": [round(value, 3) for value in bounds["min"]],
            "max": [round(value, 3) for value in bounds["max"]],
        },
    }
    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return report


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    if len(args) != 4:
        raise SystemExit("usage: continent_map.py -- <map.json> <style.json> <out.glb> <report.json>")
    map_path, style_path, glb_path, report_path = (Path(value).resolve() for value in args)
    layout = json.loads(map_path.read_text(encoding="utf-8"))
    style = json.loads(style_path.read_text(encoding="utf-8"))
    if "layout" not in layout:
        raise SystemExit("map source needs an explicit layout block")
    glb_path.parent.mkdir(parents=True, exist_ok=True)
    builder = build_scene(layout["layout"] | {"bounds_m": layout["bounds_m"]}, style)
    report = export_scene(builder, style, glb_path, report_path)
    print(f"PASS map scene {report['id']}: {report['triangles']} triangles, "
          f"{len(report['materials'])} materials, {report['bytes']} bytes")


if __name__ == "__main__":
    main()
