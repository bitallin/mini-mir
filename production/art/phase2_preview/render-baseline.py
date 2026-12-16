#!/usr/bin/env python3
"""Capture matching Phase 2.1 images and fresh-process render samples on Linux."""
import argparse
import json
import platform
import subprocess
import time
from pathlib import Path


def peak_rss_kib(pid):
    try:
        for line in Path(f"/proc/{pid}/status").read_text().splitlines():
            if line.startswith("VmHWM:"):
                return int(line.split()[1])
    except FileNotFoundError:
        pass
    return 0


def run(command, log):
    peak = 0
    deadline = time.monotonic() + 90
    with log.open("w") as stream:
        with subprocess.Popen(command, stdout=stream, stderr=subprocess.STDOUT) as process:
            while process.poll() is None:
                peak = max(peak, peak_rss_kib(process.pid))
                if time.monotonic() > deadline:
                    process.kill()
                    raise TimeoutError(f"Godot timed out. See {log}")
                time.sleep(0.04)
    lines = log.read_text().splitlines()
    if process.returncode or any(line.startswith(("ERROR:", "SCRIPT ERROR:")) for line in lines):
        raise RuntimeError(f"Godot failed. See {log}")
    return lines, peak


PROFILES = (("hide-hud", ["--hide-hud"]), ("no-lamps", ["--no-lamps"]))


def measure(base, log, renderer, quality, flags=()):
    args = [*base, f"--quality={quality}", "--measure-render", *flags]
    lines, peak = run(args, log)
    prefix = "RENDER_SAMPLE "
    record = next((line[len(prefix):] for line in lines if line.startswith(prefix)), None)
    if record is None:
        raise RuntimeError(f"Metrics missing. See {log}")
    metrics = json.loads(record)
    if (metrics["renderer"] != renderer or metrics["quality"] != quality
            or len(metrics["frame_intervals_ms"]) != 48 or peak == 0):
        raise RuntimeError(f"Unexpected renderer or sample count. See {log}")
    return {"peak_rss_kib": peak, **metrics}


def render(godot, project, out, renderer, repetitions, breakdown):
    data = []
    profiles = []
    base = [
        godot, "--path", str(project), "--rendering-method", renderer, "--resolution", "960x540",
        "--audio-driver", "Dummy", "--disable-vsync", "--",
    ]
    for quality in ("standard", "low"):
        target = out / f"{renderer}-{quality}"
        args = [*base, f"--quality={quality}"]
        image_log, _ = run([*args, f"--snapshot={target}.png"], target.with_suffix(".log"))
        expected = "Compatibility" if renderer == "gl_compatibility" else "Forward Mobile"
        if not any(f" - {expected} - Using Device" in line for line in image_log):
            raise RuntimeError(f"Rendered with an unexpected backend. See {target}.log")
        if not target.with_suffix(".png").is_file():
            raise RuntimeError(f"Snapshot missing for {target}")
    # Alternate both profiles within each round so transient host load affects both.
    for index in range(repetitions):
        for quality in ("standard", "low"):
            log = out / f"{renderer}-{quality}-{index+1}.log"
            data.append({"run": index+1, **measure(base, log, renderer, quality)})
    if breakdown:
        for profile, flags in PROFILES:
            for quality in ("standard", "low"):
                log = out / f"{renderer}-{quality}-{profile}.log"
                profiles.append({"profile": profile, **measure(base, log, renderer, quality, flags)})
    return data, profiles


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--project", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--renderer", action="append", choices=("gl_compatibility", "mobile"))
    parser.add_argument("--repetitions", default=3, type=int)
    parser.add_argument("--breakdown", action="store_true",
                        help="Also measure --hide-hud and --no-lamps profiles.")
    args = parser.parse_args()
    if args.repetitions < 1:
        parser.error("--repetitions requires at least one run")
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    records, profiles = [], []
    for renderer in args.renderer or ("gl_compatibility", "mobile"):
        samples, extra = render(args.godot, args.project.resolve(), out, renderer,
                                args.repetitions, args.breakdown)
        (out / f"{renderer}-samples.json").write_text(json.dumps(samples, indent=2) + "\n")
        records.extend(samples)
        profiles.extend(extra)
        print(f"PASS {renderer}, {len(samples)} runs", flush=True)
    version = subprocess.check_output([args.godot, "--version"], text=True).strip()
    header = {"os": platform.platform(), "godot": version, "viewport": [960, 540],
              "warmup_frames": 12, "samples_per_run": 48}
    result = {**header, "runs": records}
    (out / "render-samples.json").write_text(json.dumps(result, indent=2) + "\n")
    if args.breakdown:
        breakdown = {**header, "runs": profiles}
        (out / "render-breakdown.json").write_text(json.dumps(breakdown, indent=2) + "\n")
        print(f"PASS Phase 2 render breakdown, {len(profiles)} runs", flush=True)
    print(f"PASS Phase 2 render baseline, {len(records)} runs; {out}")


if __name__ == "__main__":
    main()
