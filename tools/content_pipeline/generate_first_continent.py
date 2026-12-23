#!/usr/bin/env python3
"""Regenerate all First Continent content, asset specs and map styles.

Run from the repository root:
  .venv/bin/python tools/content_pipeline/generate_first_continent.py
"""

import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))

import continent_content


def write_json(path, payload):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def write_all(root, sync_waywatcher=True):
    root = Path(root)
    data = continent_content.build_all()
    counts = {}
    for slug, record in data["asset_specs"].items():
        write_json(root / "production/art/assets" / f"{slug}.json", record)
    counts["asset_specs"] = len(data["asset_specs"])
    for slug, record in data["texture_specs"].items():
        write_json(root / "production/art/textures" / f"{slug}.json", record)
    counts["texture_specs"] = len(data["texture_specs"])
    for slug, record in data["asset_registry"].items():
        write_json(root / "content/assets" / f"{slug}.json", record)
    counts["asset_registry_new"] = len(data["asset_registry"])
    for slug, record in data["items"].items():
        write_json(root / "content/items" / f"{slug}.json", record)
    counts["items_new"] = len(data["items"])
    for slug, record in data["monsters"].items():
        write_json(root / "content/monsters" / f"{slug}.json", record)
    counts["monsters_new"] = len(data["monsters"])
    for slug, record in data["maps"].items():
        write_json(root / "content/maps" / f"{slug}.json", record)
    counts["maps_new"] = len(data["maps"])
    for slug, record in data["styles"].items():
        write_json(root / "production/art/maps" / f"{slug}.json", record)
    counts["styles"] = len(data["styles"])
    for slug, record in data["combat"].items():
        write_json(root / "content/combat" / f"{slug}.json", record)
    counts["combat"] = len(data["combat"])
    for slug, record in data["growth"].items():
        write_json(root / "content/growth" / f"{slug}.json", record)
    counts["growth"] = len(data["growth"])
    for slug, record in data["portals"].items():
        write_json(root / "content/portals" / f"{slug}.json", record)
    counts["portals_new"] = len(data["portals"])
    for slug, record in data["npcs"].items():
        write_json(root / "content/npcs" / f"{slug}.json", record)
    counts["npcs_new"] = len(data["npcs"])
    for slug, record in data["quests"].items():
        write_json(root / "content/quests" / f"{slug}.json", record)
    counts["quests_new"] = len(data["quests"])
    if sync_waywatcher:
        way_path = root / "content/assets/waywatcher.json"
        way = json.loads(way_path.read_text(encoding="utf-8"))
        existing = {item["asset"] for item in way.get("attachments", [])}
        for slug in sorted(data["asset_registry"]):
            entry = data["asset_registry"][slug]
            if entry["category"] != "equipment":
                continue
            asset_id = entry["id"]
            if asset_id in existing:
                continue
            way.setdefault("attachments", []).append({
                "socket": "weapon_r", "asset": asset_id,
                "position_m": [0, 0, 0], "rotation_deg": [0, 0, 0],
                "scale": [1, 1, 1], "default": False,
            })
        write_json(way_path, way)
        counts["waywatcher_attachments"] = len(way["attachments"])
    overview = {
        "schema_version": 1,
        "continent": "第一大陆 · 烬月大陆",
        "maps": sorted(data["maps"]),
        "styles": sorted(data["styles"]),
        "portals": len(data["portals"]),
        "new_assets": sorted(data["asset_registry"]),
        "monsters": sorted(data["monsters"]),
        "items": sorted(data["items"]),
        "npcs": sorted(data["npcs"]),
        "quests": sorted(data["quests"]),
        "counts": counts,
    }
    write_json(root / "docs/reports/first-continent/continent-manifest.json", overview)
    return overview


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=ROOT)
    parser.add_argument("--skip-waywatcher", action="store_true")
    args = parser.parse_args()
    overview = write_all(args.repo_root, sync_waywatcher=not args.skip_waywatcher)
    print(json.dumps(overview["counts"], ensure_ascii=False, sort_keys=True))


if __name__ == "__main__":
    main()
