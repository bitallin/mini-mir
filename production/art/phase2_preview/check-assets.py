#!/usr/bin/env python3
"""Validate generated Nightfall asset manifests against the checked-in ledger."""

import argparse
from pathlib import Path

from asset_manifest import AssetError, load_spec, read_json, validate_manifest


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("spec", type=Path)
    parser.add_argument("manifests", nargs="+", type=Path)
    parser.add_argument("--repo-root", type=Path)
    args = parser.parse_args()
    try:
        spec = load_spec(args.spec)
        repo_root = args.repo_root or args.spec.resolve().parents[3]
        for path in args.manifests:
            manifest = read_json(path)
            validate_manifest(spec, manifest, base_dir=path.parent, repo_root=repo_root)
            metrics = manifest["metrics"]
            print(f"PASS {manifest['asset_id']}  mode={manifest['mode']}  triangles={metrics['triangles']}  "
                  f"meshes={metrics['meshes']}  materials={metrics['materials']}  bytes={metrics['bytes']}  "
                  f"sha256={manifest['artifact']['sha256'][:12]}")
    except (AssetError, OSError) as exc:
        parser.exit(1, f"Asset manifest failed: {exc}\n")


if __name__ == "__main__":
    main()
