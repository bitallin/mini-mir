#!/usr/bin/env python3
"""Validate the Nightfall HUD texture ledger against source and packed WebP files."""

import argparse
from pathlib import Path

from texture_manifest import TextureError, validate_textures


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("spec", type=Path)
    parser.add_argument("--repo-root", type=Path)
    args = parser.parse_args()
    try:
        repo_root = args.repo_root or args.spec.resolve().parents[3]
        results = validate_textures(args.spec, repo_root)
    except (TextureError, OSError) as exc:
        parser.exit(1, f"Texture manifest failed: {exc}\n")
    for output_id, info in results["outputs"].items():
        print(f"PASS {output_id}  kind={info['kind']}  {info['width']}x{info['height']}  "
              f"bytes={info['bytes']}  sha256={info['sha256'][:12]}")


if __name__ == "__main__":
    main()
