#!/usr/bin/env python3
"""Regenerate base-equipment item, affix, gear asset specs and registry files."""

import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))

import equipment_content


def write_json(path, payload):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def write_all(root):
    root = Path(root)
    data = equipment_content.build_all()
    for slug, record in data["asset_specs"].items():
        write_json(root / "production/art/assets" / f"{slug}.json", record)
    for slug, record in data["texture_specs"].items():
        write_json(root / "production/art/textures" / f"{slug}.json", record)
    for slug, record in data["asset_registry"].items():
        write_json(root / "content/assets" / f"{slug}.json", record)
    for slug, record in data["items"].items():
        write_json(root / "content/items" / f"{slug}.json", record)
    for slug, record in data["affixes"].items():
        write_json(root / "content/affixes" / f"{slug}.json", record)
    return {
        "assets": len(data["asset_registry"]), "items": len(data["items"]),
        "affixes": len(data["affixes"]),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=ROOT)
    args = parser.parse_args()
    print(json.dumps(write_all(args.repo_root), sort_keys=True))


if __name__ == "__main__":
    main()
