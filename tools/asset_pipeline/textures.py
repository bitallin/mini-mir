"""Deterministic procedural texture authoring for Phase 2.2 assets."""

import argparse
import hashlib
import json
import math
import struct
import sys
import tempfile
import zlib
from pathlib import Path

POWER_OF_TWO = {64, 128, 256, 512, 1024}
ALBEDO_TYPES = {"cloth", "leather", "metal", "stone", "wood", "crystal"}


def read_json(path):
    def unique(pairs):
        data = {}
        key_seen = {}
        for key, value in pairs:
            if key in data:
                raise ValueError(f"{path}: duplicate JSON property {key}")
            data[key] = value
        return data
    try:
        return json.loads(Path(path).read_text(encoding="utf-8"), object_pairs_hook=unique)
    except ValueError as exc:
        raise ValueError(f"{path}: {exc}") from exc


def png_info(payload):
    if len(payload) < 33 or payload[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG file")
    length, chunk_type = struct.unpack(">I4s", payload[8:16])
    if length != 13 or chunk_type != b"IHDR":
        raise ValueError("PNG is missing IHDR")
    width, height, depth, color_type, compression, filtering, interlace = struct.unpack(">IIBBBBB", payload[16:29])
    if depth != 8 or color_type != 2 or compression != 0 or filtering != 0 or interlace != 0:
        raise ValueError("PNG must be non-interlaced 8-bit RGB")
    return {"width": width, "height": height, "channels": "RGB", "bit_depth": depth}


def write_png(width, height, pixel_bytes):
    if len(pixel_bytes) != width * height * 3:
        raise ValueError("pixel buffer length does not match dimensions")
    stride = width * 3
    raw = bytearray((stride + 1) * height)
    offset = 0
    for y in range(height):
        raw[offset] = 0
        raw[offset + 1:offset + 1 + stride] = pixel_bytes[y * stride:(y + 1) * stride]
        offset += stride + 1

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(raw), 6))
            + chunk(b"IEND", b""))


def _mix(value):
    value &= 0xFFFFFFFF
    value = (value ^ (value >> 16)) * 0x45D9F3B & 0xFFFFFFFF
    value = (value ^ (value >> 16)) * 0x45D9F3B & 0xFFFFFFFF
    return (value ^ (value >> 16)) & 0xFFFFFFFF


def _lattice(px, py, seed):
    values = [0.0] * (px * py)
    index = 0
    for y in range(py):
        for x in range(px):
            key = (x * 73856093) ^ (y * 19349663) ^ ((seed + 11) * 83492791)
            values[index] = (_mix(key) & 0xFFFF) / 65535.0
            index += 1
    return values


def periodic_noise(width, height, px, py, seed):
    values = _lattice(px, py, seed)
    xs = []
    for x in range(width):
        position = ((x + 0.5) / width) * px
        low = int(position)
        frac = position - low
        smooth = frac * frac * (3.0 - 2.0 * frac)
        xs.append((low % px, (low + 1) % px, smooth))
    ys = []
    for y in range(height):
        position = ((y + 0.5) / height) * py
        low = int(position)
        frac = position - low
        smooth = frac * frac * (3.0 - 2.0 * frac)
        ys.append((low % py, (low + 1) % py, smooth))
    field = [0.0] * (width * height)
    for y in range(height):
        y0, y1, sy = ys[y]
        row0, row1 = y0 * px, y1 * px
        out_row = y * width
        for x in range(width):
            x0, x1, sx = xs[x]
            a = values[row0 + x0]
            b = values[row0 + x1]
            c = values[row1 + x0]
            d = values[row1 + x1]
            top = a + (b - a) * sx
            bottom = c + (d - c) * sx
            field[out_row + x] = top + (bottom - top) * sy
    return field


def _clamp01(value):
    if value <= 0.0:
        return 0.0
    if value >= 1.0:
        return 1.0
    return value


def _pixel_rgb(value, red=1.0, green=1.0, blue=1.0):
    return (max(0, min(255, int(round(_clamp01(value * red) * 255.0)))),
            max(0, min(255, int(round(_clamp01(value * green) * 255.0)))),
            max(0, min(255, int(round(_clamp01(value * blue) * 255.0)))))


def render_texture(entry):
    width, height = entry["width"], entry["height"]
    pattern = entry["pattern"]
    kind = pattern["type"]
    seed = int(pattern["seed"])
    count = width * height
    pixels = bytearray(count * 3)
    if kind == "orm":
        ranges = {}
        for name in ("roughness", "metallic", "occlusion"):
            low, high = pattern[name]
            if not 0.0 <= low <= high <= 1.0:
                raise ValueError(f"{entry['name']}: invalid {name} range")
            ranges[name] = (float(low), float(high))
        low = periodic_noise(width, height, 6, 6, seed)
        mid = periodic_noise(width, height, 22, 22, seed + 3)
        fine = periodic_noise(width, height, 48, 48, seed + 7)
        rough_lo, rough_hi = ranges["roughness"]
        metal_lo, metal_hi = ranges["metallic"]
        occ_lo, occ_hi = ranges["occlusion"]
        for index in range(count):
            a, b, c = low[index], mid[index], fine[index]
            roughness = rough_lo + (rough_hi - rough_lo) * (0.55 * a + 0.45 * b)
            metallic = metal_lo + (metal_hi - metal_lo) * (0.5 * a + 0.5 * fine[index])
            occlusion = occ_lo + (occ_hi - occ_lo) * (0.55 * c + 0.45 * a)
            offset = index * 3
            pixels[offset] = max(0, min(255, int(round(occlusion * 255.0))))
            pixels[offset + 1] = max(0, min(255, int(round(roughness * 255.0))))
            pixels[offset + 2] = max(0, min(255, int(round(metallic * 255.0))))
        return write_png(width, height, pixels)

    if kind not in ALBEDO_TYPES:
        raise ValueError(f"{entry['name']}: unsupported albedo pattern {kind}")
    strength = float(pattern.get("strength", 1.0))
    if not 0.2 <= strength <= 1.5:
        raise ValueError(f"{entry['name']}: strength must stay between 0.2 and 1.5")
    n_low = periodic_noise(width, height, 6, 6, seed)
    n_mid = periodic_noise(width, height, 22, 22, seed + 5)
    n_fine = periodic_noise(width, height, 52, 52, seed + 9)
    xs_u = [((x + 0.5) / width) for x in range(width)]
    ys_v = [((y + 0.5) / height) for y in range(height)]
    for y in range(height):
        v = ys_v[y]
        row = y * width
        for x in range(width):
            u = xs_u[x]
            index = row + x
            a, b, c = n_low[index], n_mid[index], n_fine[index]
            red = green = blue = 1.0
            if kind == "cloth":
                weave = math.sin(math.tau * u * 32.0) * math.sin(math.tau * v * 32.0)
                value = 0.955 + strength * (0.10 * (0.55 * a + 0.25 * b + 0.20 * c - 0.5) + 0.028 * weave)
                tint = 0.022 * strength * (b - c)
                red, green, blue = 1.0 + tint, 1.0, 1.0 - tint * 1.15
            elif kind == "leather":
                value = 0.935 + strength * 0.18 * (0.50 * a + 0.30 * b + 0.20 * c - 0.50)
                tint = 0.018 * strength * (a - b)
                red, green, blue = 1.0 + tint, 1.0, 1.0 - tint
            elif kind == "metal":
                streaks = 0.55 * (b - 0.5) + 0.45 * (c - 0.5)
                patina = max(0.0, a - 0.62) * 2.4 * strength
                value = 0.955 + strength * 0.085 * streaks - 0.18 * patina
                red, green, blue = 1.0 - 0.12 * patina, 1.0 - 0.025 * patina, 1.0 - 0.075 * patina
            elif kind == "stone":
                value = 0.905 + strength * (0.13 * (a - 0.5) + 0.09 * (b - 0.5))
                crack = max(0.0, 0.14 - c) / 0.14
                value -= strength * 0.11 * crack
                moss = max(0.0, b - 0.68) / 0.32 * strength
                value *= 1.0 - 0.05 * moss
                red, green, blue = 1.0 - 0.18 * moss, 1.0 - 0.02 * moss, 1.0 - 0.22 * moss
            elif kind == "wood":
                grain = 0.6 * a + 0.25 * c + 0.15 * math.sin(math.tau * (v * 3.0 + u * 0.6))
                value = 0.935 + strength * 0.12 * (grain - 0.5)
                tint = 0.020 * strength * (b - a)
                red, green, blue = 1.0 + tint, 1.0, 1.0 - tint * 1.4
            else:  # crystal
                bands = 0.5 + 0.5 * math.sin(math.tau * (u * 3.0 + v * 2.0))
                value = 0.955 + strength * (0.07 * (a - 0.5) + 0.05 * (c - 0.5) + 0.03 * (bands - 0.5))
                red, green, blue = 1.0 - 0.025 * (bands - 0.5), 1.0, 1.0 + 0.02 * bands
            value = max(0.68, min(1.0, value))
            pixels[index * 3:index * 3 + 3] = bytes(_pixel_rgb(value, red, green, blue))
    return write_png(width, height, pixels)


def load_texture_specs(repo_root):
    from jsonschema import Draft202012Validator
    from jsonschema.exceptions import SchemaError, ValidationError

    repo_root = Path(repo_root).resolve()
    schema_path = repo_root / "shared/schemas/texture-spec.schema.json"
    schema = read_json(schema_path)
    try:
        Draft202012Validator.check_schema(schema)
    except SchemaError as exc:
        raise ValueError(f"{schema_path}: {exc.message}") from exc
    validator = Draft202012Validator(schema)
    directory = repo_root / "production/art/textures"
    specs = {}
    for path in sorted(directory.glob("*.json")):
        record = read_json(path)
        try:
            validator.validate(record)
        except ValidationError as exc:
            raise ValueError(f"{path}:{exc.json_path}: {exc.message}") from exc
        if record["asset"] != "asset." + path.stem:
            raise ValueError(f"{path}: asset id must match file name")
        if record["asset"] in specs:
            raise ValueError(f"{path}: duplicate texture specification")
        names = set()
        material_maps = set()
        for entry in record["textures"]:
            if entry["name"] in names:
                raise ValueError(f"{path}: duplicate texture name {entry['name']}")
            names.add(entry["name"])
            if entry["width"] not in POWER_OF_TWO or entry["height"] not in POWER_OF_TWO:
                raise ValueError(f"{path}: {entry['name']} must use power-of-two dimensions")
            key = (entry["material"], entry["map"])
            if key in material_maps:
                raise ValueError(f"{path}: duplicate {entry['map']} for material {entry['material']}")
            material_maps.add(key)
            expected_space = "srgb" if entry["map"] == "albedo" else "linear"
            if entry["color_space"] != expected_space:
                raise ValueError(f"{path}: {entry['name']} must use {expected_space} colour space")
            if entry["channels"] != "RGB":
                raise ValueError(f"{path}: {entry['name']} must use RGB channels")
            pattern_type = entry["pattern"]["type"]
            if entry["map"] == "albedo" and pattern_type not in ALBEDO_TYPES:
                raise ValueError(f"{path}: {entry['name']} has invalid albedo pattern")
            if entry["map"] == "orm" and pattern_type != "orm":
                raise ValueError(f"{path}: {entry['name']} must use the orm pattern")
        specs[record["asset"]] = {"path": path, "spec": record}
    if not specs:
        raise ValueError(f"{directory}: no texture specifications")
    return specs


def build_textures(repo_root, output_dir):
    specs = load_texture_specs(repo_root)
    output_dir = Path(output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)
    metadata = {}
    for asset_id in sorted(specs):
        records = []
        for entry in specs[asset_id]["spec"]["textures"]:
            payload = render_texture(entry)
            info = png_info(payload)
            if info["width"] != entry["width"] or info["height"] != entry["height"]:
                raise ValueError(f"{entry['name']}: rendered dimensions do not match the spec")
            target = output_dir / entry["name"]
            with tempfile.TemporaryDirectory(dir=output_dir) as staging:
                temporary = Path(staging) / entry["name"]
                temporary.write_bytes(payload)
                temporary.replace(target)
            records.append({
                "name": entry["name"],
                "material": entry["material"],
                "map": entry["map"],
                "width": entry["width"],
                "height": entry["height"],
                "color_space": entry["color_space"],
                "channels": entry["channels"],
                "sha256": hashlib.sha256(payload).hexdigest(),
                "bytes": len(payload),
            })
        metadata[asset_id] = records
    return metadata


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--out", type=Path, default=Path("build/phase2-assets/textures"))
    args = parser.parse_args()
    try:
        metadata = build_textures(args.repo_root, args.out)
    except (OSError, ValueError) as exc:
        parser.exit(1, f"Texture build failed: {exc}\n")
    count = sum(len(records) for records in metadata.values())
    total = sum(record["bytes"] for records in metadata.values() for record in records)
    print(f"Built {count} textures ({total} bytes) in {args.out}")


if __name__ == "__main__":
    main()
