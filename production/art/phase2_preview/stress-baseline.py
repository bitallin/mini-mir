#!/usr/bin/env python3
"""Measure the local 20/50/100 dynamic-entity render pressure ladder on Linux."""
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


def run(command, log, deadline_seconds):
    peak = 0
    deadline = time.monotonic() + deadline_seconds
    with log.open("w") as stream:
        with subprocess.Popen(command, stdout=stream, stderr=subprocess.STDOUT) as process:
            while process.poll() is None:
                peak = max(peak, peak_rss_kib(process.pid))
                if time.monotonic() > deadline:
                    process.kill()
                    raise TimeoutError(f"Godot timed out. See {log}")
                time.sleep(0.05)
    lines = log.read_text().splitlines()
    if process.returncode or any(line.startswith(("ERROR:", "SCRIPT ERROR:")) for line in lines):
        raise RuntimeError(f"Godot failed. See {log}")
    return lines, peak


def measure(godot, project, out, renderer, quality, entities, index, timeout):
    log = out / f"{renderer}-{quality}-{entities}-{index}.log"
    args = [
        godot, "--path", str(project), "--rendering-method", renderer, "--resolution", "960x540",
        "--audio-driver", "Dummy", "--disable-vsync", "--",
        f"--quality={quality}", f"--stress={entities}", "--measure-stress",
    ]
    lines, peak = run(args, log, timeout)
    prefix = "STRESS_SAMPLE "
    record = next((line[len(prefix):] for line in lines if line.startswith(prefix)), None)
    if record is None:
        raise RuntimeError(f"Stress metrics missing. See {log}")
    metrics = json.loads(record)
    if (metrics["renderer"] != renderer or metrics["quality"] != quality
            or metrics["entities"] != entities or len(metrics["frame_intervals_ms"]) != 48
            or peak == 0):
        raise RuntimeError(f"Unexpected renderer, entity count or sample count. See {log}")
    return {"run": index, "peak_rss_kib": peak, **metrics}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--project", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--renderer", action="append", choices=("gl_compatibility", "mobile"))
    parser.add_argument("--entities", default="20,50,100")
    parser.add_argument("--repetitions", default=1, type=int)
    parser.add_argument("--timeout", default=900, type=int)
    args = parser.parse_args()
    counts = [int(value) for value in args.entities.split(",")]
    if any(count < 1 or count > 200 for count in counts):
        parser.error("--entities must list counts from 1 to 200")
    if args.repetitions < 1:
        parser.error("--repetitions requires at least one run")
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    records = []
    for renderer in args.renderer or ("gl_compatibility", "mobile"):
        runs = 0
        for index in range(1, args.repetitions + 1):
            for entities in counts:
                for quality in ("standard", "low"):
                    records.append(measure(args.godot, args.project.resolve(), out, renderer,
                                           quality, entities, index, args.timeout))
                    runs += 1
        print(f"PASS {renderer}, {runs} runs", flush=True)
    version = subprocess.check_output([args.godot, "--version"], text=True).strip()
    header = {
        "os": platform.platform(), "godot": version, "viewport": [960, 540],
        "warmup_frames": 12, "samples_per_run": 48, "entities": counts,
        "distribution": "1/3 geared Warden alternating common/legendary weapon, "
                        "2/3 Barkkin; deterministic spiral placement and looping motion",
    }
    result = {**header, "runs": records}
    (out / "render-stress.json").write_text(json.dumps(result, indent=2) + "\n")
    print(f"PASS Phase 2 entity render stress, {len(records)} runs; {out}")


if __name__ == "__main__":
    main()
