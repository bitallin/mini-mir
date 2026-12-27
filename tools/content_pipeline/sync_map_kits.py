"""Publish continent map kits (CC0 PBR textures + per-biome theme parameters) to the client."""

import argparse
import hashlib
import json
import re
import tempfile
from pathlib import Path

KINDS = ("diffuse", "normal", "arm")
GROUND_LAYERS = ("earth", "road", "paving")
SURFACE_KEYS = ("paving", "road", "stone", "stone_light", "dark_stone", "deep_stone", "rock", "wood", "roof", "bark")
RES_TEXTURE_DIR = "res://assets/generated/map_kit/"
HEX_COLOR = re.compile(r"^[0-9a-f]{6}$")
# 客户端按 512² + mipmap + VRAM 压缩导入（1K 源保留在 production/art/kits）。
CLIENT_TEXTURE_SIZE_LIMIT = 512
CLIENT_TEXTURE_COMPRESS_MODE = 2
IMPORT_TEMPLATE = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode={mode}
compress/high_quality=false
compress/normal_map={normal_map}
mipmaps/generate=true
mipmaps/limit=-1
process/size_limit={size_limit}
detect_3d/compress_to=0
"""
IMPORT_MARKER = "compress/mode=%d" % CLIENT_TEXTURE_COMPRESS_MODE
IMPORT_SIZE_MARKER = "process/size_limit=%d" % CLIENT_TEXTURE_SIZE_LIMIT


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def _check_color(value, where):
    if not isinstance(value, str) or not HEX_COLOR.match(value):
        raise ValueError(f"{where}: color must be 6 hex digits, got {value!r}")


def _check_surface(defn, textures, where, expected_projection):
    if not isinstance(defn, dict):
        raise ValueError(f"{where}: surface must be an object")
    tex = defn.get("tex")
    if tex not in textures:
        raise ValueError(f"{where}: unknown texture {tex!r}")
    _check_color(defn.get("tint"), f"{where}.tint")
    for field in ("brightness", "saturation", "contrast", "tile", "normal"):
        value = defn.get(field)
        if not isinstance(value, (int, float)) or isinstance(value, bool) or value <= 0:
            raise ValueError(f"{where}.{field}: must be a positive number")
    if defn.get("projection", 0) != expected_projection:
        raise ValueError(f"{where}.projection: expected {expected_projection}")


def validate_kit(kit, kit_dir):
    if kit.get("schema_version") != 1:
        raise ValueError("kit schema_version must be 1")
    kit_id = kit.get("id")
    if not isinstance(kit_id, str) or not kit_id or not re.match(r"^[a-z][a-z0-9_]*$", kit_id):
        raise ValueError(f"invalid kit id {kit_id!r}")
    textures = kit.get("textures")
    if not isinstance(textures, dict) or not textures:
        raise ValueError(f"{kit_id}: kit needs textures")
    resolved = {}
    for tex_id, record in textures.items():
        files = record.get("files") if isinstance(record, dict) else None
        digests = record.get("sha256") if isinstance(record, dict) else None
        if not isinstance(files, dict) or not isinstance(digests, dict):
            raise ValueError(f"{kit_id}.{tex_id}: textures need files and sha256 records")
        if record.get("license") != "CC0-1.0":
            raise ValueError(f"{kit_id}.{tex_id}: only CC0-1.0 textures may be published")
        resolved[tex_id] = {}
        for kind in KINDS:
            relative = files.get(kind)
            expected = digests.get(kind)
            if not isinstance(relative, str) or not isinstance(expected, str):
                raise ValueError(f"{kit_id}.{tex_id}: missing {kind} file or digest")
            source = (kit_dir / relative).resolve()
            if kit_dir.resolve() not in source.parents or not source.is_file():
                raise ValueError(f"{kit_id}.{tex_id}: {kind} texture is missing or outside the kit folder")
            payload = source.read_bytes()
            if sha256(payload) != expected:
                raise ValueError(f"{kit_id}.{tex_id}: {kind} texture does not match its SHA-256")
            resolved[tex_id][kind] = payload
    themes = kit.get("themes")
    if not isinstance(themes, dict) or not themes:
        raise ValueError(f"{kit_id}: kit needs themes")
    for theme_id, theme in themes.items():
        where = f"{kit_id}.{theme_id}"
        surfaces = theme.get("surfaces") if isinstance(theme, dict) else None
        if not isinstance(surfaces, dict):
            raise ValueError(f"{where}: theme needs surfaces")
        ground = surfaces.get("ground")
        if not isinstance(ground, dict):
            raise ValueError(f"{where}: theme needs ground layers")
        for layer in GROUND_LAYERS:
            _check_surface(ground.get(layer), textures, f"{where}.ground.{layer}", 0)
        for key in SURFACE_KEYS:
            _check_surface(surfaces.get(key), textures, f"{where}.{key}", 0 if key in ("paving", "road") else 1)
        inlay = theme.get("inlay")
        if not isinstance(inlay, dict) or inlay.get("mode") not in (0, 1, 2, 3):
            raise ValueError(f"{where}.inlay: mode must be 0..3")
        center = inlay.get("center")
        if not isinstance(center, list) or len(center) != 2 or not all(isinstance(v, (int, float)) for v in center):
            raise ValueError(f"{where}.inlay: center must be [x, z]")
        _check_color(inlay.get("color"), f"{where}.inlay.color")
    return resolved


def load_kits(kits_root):
    kits_root = Path(kits_root)
    kits = {}
    for path in sorted(kits_root.glob("*/kit.json")):
        kit = json.loads(path.read_text(encoding="utf-8"))
        resolved = validate_kit(kit, path.parent)
        if kit["id"] in kits:
            raise ValueError(f"duplicate kit id {kit['id']}")
        kits[kit["id"]] = (kit, resolved)
    if not kits:
        raise ValueError(f"{kits_root}: no map kits found")
    return kits


def sync_map_kits(repo_root, target, manifest_path):
    repo_root = Path(repo_root).resolve()
    kits = load_kits(repo_root / "production/art/kits")
    target = Path(target)
    target.mkdir(parents=True, exist_ok=True)
    payloads = {}
    manifest = {"schema_version": 1, "source": "production/art/kits", "kits": {}}
    for kit_id, (kit, resolved) in kits.items():
        textures = {}
        for tex_id, kinds in resolved.items():
            entry = {}
            for kind, payload in kinds.items():
                filename = f"{tex_id}_{kind}.jpg"
                if filename in payloads and payloads[filename] != payload:
                    raise ValueError(f"{filename}: conflicting texture payloads")
                payloads[filename] = payload
                entry[kind] = RES_TEXTURE_DIR + filename
            textures[tex_id] = entry
        manifest["kits"][kit_id] = {
            "display_name": kit.get("display_name", kit_id),
            "textures": textures,
            "themes": kit["themes"],
        }
    for filename, payload in sorted(payloads.items()):
        with tempfile.TemporaryDirectory(dir=target) as staging:
            temporary = Path(staging) / filename
            temporary.write_bytes(payload)
            temporary.replace(target / filename)
        import_path = target / (filename + ".import")
        existing = import_path.read_text(encoding="utf-8") if import_path.is_file() else ""
        # 法线贴图按普通 RGB 数据压缩（不做 RGTC 法线解码），着色器直接读取 xyz。
        if IMPORT_MARKER not in existing or IMPORT_SIZE_MARKER not in existing or "compress/normal_map=0" not in existing:
            import_path.write_text(IMPORT_TEMPLATE.format(mode=CLIENT_TEXTURE_COMPRESS_MODE, normal_map=0, size_limit=CLIENT_TEXTURE_SIZE_LIMIT), encoding="utf-8")
    for stale in target.iterdir():
        if stale.name.endswith(".jpg") and stale.name not in payloads:
            stale.unlink()
        elif stale.name.endswith(".jpg.import") and stale.name[:-len(".import")] not in payloads:
            stale.unlink()
    manifest_path = Path(manifest_path)
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=manifest_path.parent) as staging:
        temporary = Path(staging) / manifest_path.name
        temporary.write_text(json.dumps(manifest, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
        temporary.replace(manifest_path)
    return manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--target", type=Path, required=True)
    parser.add_argument("--manifest", type=Path, required=True)
    args = parser.parse_args()
    try:
        manifest = sync_map_kits(args.repo_root, args.target, args.manifest)
    except (OSError, ValueError, KeyError, json.JSONDecodeError) as exc:
        parser.exit(1, f"Map kit sync failed: {exc}\n")
    files = sum(len(entry) for kit in manifest["kits"].values() for entry in kit["textures"].values())
    print(f"Synced {len(manifest['kits'])} map kit(s), {files} textures to {args.target}")


if __name__ == "__main__":
    main()
