#!/usr/bin/env python3
"""Validate the Nightfall procedural SFX ledger and tracked WAV files."""

import argparse
from pathlib import Path

from audio_manifest import AudioError, validate_audio


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("spec", type=Path)
    parser.add_argument("--repo-root", type=Path)
    args = parser.parse_args()
    try:
        repo_root = args.repo_root or args.spec.resolve().parents[3]
        results = validate_audio(args.spec, repo_root)
    except (AudioError, OSError) as exc:
        parser.exit(1, f"Audio manifest failed: {exc}\n")
    for output_id, info in results["outputs"].items():
        loop = "  loop=true" if info.get("loop") else ""
        print(f"PASS {output_id}  clip={info['clip']}  {info['duration_ms']}ms  "
              f"bytes={info['bytes']}{loop}  sha256={info['sha256'][:12]}")


if __name__ == "__main__":
    main()
