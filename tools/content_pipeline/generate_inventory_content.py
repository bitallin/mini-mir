#!/usr/bin/env python3
"""Write inventory item definitions and rebuild all item SVG icons.

Run from the repository root:
  .venv/bin/python tools/content_pipeline/generate_inventory_content.py
"""

import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))

import inventory_content
import item_icons


def write_json(path, payload):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def write_all(root):
    root = Path(root)
    data = inventory_content.build_all()
    for slug, record in data["items"].items():
        write_json(root / "content/items" / f"{slug}.json", record)
    # Collect the full item catalogue from disk so every definition gets an icon.
    items = {}
    for path in sorted((root / "content/items").glob("*.json")):
        record = json.loads(path.read_text(encoding="utf-8"))
        slug = record["id"].removeprefix("item.")
        if record.get("kind", "equipment") != "equipment":
            continue
        items[slug] = record
    icons = item_icons.all_icons(items)
    icon_dir = root / "apps/client/combat/icons/items"
    icon_dir.mkdir(parents=True, exist_ok=True)
    for name, content in sorted(icons.items()):
        (icon_dir / name).write_text(content, encoding="utf-8")
    return {"items": len(data["items"]), "equipment_icons": len(items), "icon_files": len(icons)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=ROOT)
    args = parser.parse_args()
    print(json.dumps(write_all(args.repo_root), sort_keys=True))


if __name__ == "__main__":
    main()
