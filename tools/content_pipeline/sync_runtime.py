"""Publish the approved procedural audio subset into the formal client project."""

import argparse
import hashlib
import json
import tempfile
from pathlib import Path

RUNTIME_AUDIO = (
    "ambience.gate",
    "music.nightfall",
    "sfx.swing",
    "sfx.hit",
    "sfx.dodge",
    "sfx.deny",
    "sfx.warning",
    "sfx.hurt",
    "sfx.low_life",
    "sfx.death",
    "sfx.clear",
    "sfx.loot",
    "sfx.relic",
    "sfx.boss_intro",
    "sfx.boss_enrage",
    "sfx.boss_death",
    "sfx.pickup",
    "sfx.levelup",
    "sfx.step_stone_1",
    "sfx.step_stone_2",
    "sfx.step_grass_1",
    "sfx.step_grass_2",
    "ui.tap",
    "ui.cancel",
    "ui.ready",
    "ui.use",
    "ui.lock",
    "ui.split",
    "ui.salvage",
    "ui.enhance",
    "ui.map_open",
    "ui.map_close",
    "ui.map_tab",
    "ui.map_pin",
    "ui.travel_cast",
    "ui.travel_arrive",
    "ui.waypoint_unlock",
    "ui.nav_start",
    "ui.nav_arrive",
    "ui.nav_cancel",
    "sfx.warrior_slaughter",
    "sfx.warrior_trance",
    "sfx.warrior_half_moon",
    "sfx.warrior_pierce",
    "sfx.warrior_fire_sword",
    "sfx.warrior_fire_burst",
    "sfx.warrior_charge",
    "sfx.warrior_sky_cleave",
    "sfx.warrior_sun_chase",
    "sfx.warrior_stun",
    "sfx.warrior_flame_wheel",
    "sfx.warrior_moon_cleave",
    "sfx.warrior_iron_vow",
)


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def sync_runtime(repo_root, target, manifest_path):
    repo_root = Path(repo_root).resolve()
    ledger_path = repo_root / "production/art/audio/audio.json"
    ledger = json.loads(ledger_path.read_text(encoding="utf-8"))
    outputs = ledger.get("outputs", {})
    target = Path(target)
    target.mkdir(parents=True, exist_ok=True)
    records = []
    payloads = {}
    for clip_id in RUNTIME_AUDIO:
        if clip_id not in outputs:
            raise ValueError(f"{ledger_path}: missing selected runtime clip {clip_id}")
        entry = outputs[clip_id]
        source = repo_root / entry["path"]
        if not source.is_file():
            raise ValueError(f"{source}: runtime audio source is missing")
        payload = source.read_bytes()
        if len(payload) != entry["bytes"] or sha256(payload) != entry["sha256"]:
            raise ValueError(f"{source}: runtime audio does not match its ledger")
        filename = source.name
        if filename in payloads:
            raise ValueError(f"{clip_id}: duplicate runtime audio filename {filename}")
        payloads[filename] = payload
        records.append({
            "id": clip_id,
            "kind": entry["kind"],
            "file": filename,
            "sha256": entry["sha256"],
            "bytes": len(payload),
            "source": entry["path"],
        })
    for filename, payload in payloads.items():
        with tempfile.TemporaryDirectory(dir=target) as staging:
            temporary = Path(staging) / filename
            temporary.write_bytes(payload)
            temporary.replace(target / filename)
    manifest = {"schema_version": 1, "source_ledger": "production/art/audio/audio.json", "clips": records}
    manifest_path = Path(manifest_path)
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=manifest_path.parent) as staging:
        temporary = Path(staging) / manifest_path.name
        temporary.write_text(json.dumps(manifest, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
        temporary.replace(manifest_path)
    return records


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--target", type=Path, required=True)
    parser.add_argument("--manifest", type=Path, required=True)
    args = parser.parse_args()
    try:
        records = sync_runtime(args.repo_root, args.target, args.manifest)
    except (OSError, ValueError, KeyError) as exc:
        parser.exit(1, f"Runtime audio sync failed: {exc}\n")
    print(f"Synced {len(records)} runtime audio clips to {args.target}")


if __name__ == "__main__":
    main()
