"""Run the regular client against a private, in-memory Go world for art review."""
import argparse
from pathlib import Path
import socket
import subprocess
import time

ROOT = Path(__file__).resolve().parents[2]


def server_binary() -> Path:
    for name in ("mini-legend-server.exe", "mini-legend-server"):
        candidate = ROOT / "build/bin" / name
        if candidate.exists():
            return candidate
    return ROOT / "build/bin/mini-legend-server"


def run():
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", required=True)
    parser.add_argument("--look", default="")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
    host = f"127.0.0.1:{port}"
    server = server_binary()
    command = [server, "-addr", host, "-content", ROOT/"build/server-content/maps.json",
               "-map", "map.embermoon_wilds"]
    with subprocess.Popen(command, cwd=ROOT) as world:
        try:
            for _ in range(100):
                if world.poll() is not None:
                    raise RuntimeError("private review server failed to start")
                try:
                    with socket.create_connection(("127.0.0.1", port), timeout=.1):
                        break
                except OSError:
                    time.sleep(.05)
            else:
                raise TimeoutError("private world startup timed out")
            client = [args.godot, "--path", ROOT/"apps/client", "--script",
                      "res://addons/art_atelier/live.gd", "--", "--world-url", "ws://"+host+"/world"]
            if args.look:
                client.append("--look="+args.look)
            if args.check:
                client[1:1] = ["--audio-driver", "Dummy"]
                client.append("--check")
            subprocess.run(client, cwd=ROOT, check=True, timeout=75 if args.check else None)
        finally:
            if world.poll() is None:
                world.terminate()
                try:
                    world.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    world.kill()


if __name__ == "__main__":
    run()
