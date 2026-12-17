#!/usr/bin/env python3
"""Validate the Nightfall shader/VFX source ledger and Godot check-in sources."""

import argparse
from pathlib import Path

from effect_manifest import EffectError, validate_effects


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("spec", type=Path)
    parser.add_argument("--repo-root", type=Path)
    args = parser.parse_args()
    try:
        repo_root = args.repo_root or args.spec.resolve().parents[3]
        results = validate_effects(args.spec, repo_root)
    except (EffectError, OSError) as exc:
        parser.exit(1, f"Effect manifest failed: {exc}\n")
    for shader_id, info in results["outputs"].items():
        modes = ",".join(info["render_modes"]) or "-"
        print(f"PASS {shader_id}  {info['shader_type']}  modes={modes}  "
              f"uniforms={len(info['uniforms'])}  bytes={info['bytes']}  "
              f"sha256={info['sha256'][:12]}  consumers={','.join(info['consumers'])}")
    bundle = results["bundle"]
    print(f"PASS bundle  shaders={bundle['shaders']}  uniforms={bundle['uniforms']}  bytes={bundle['bytes']}")


if __name__ == "__main__":
    main()
