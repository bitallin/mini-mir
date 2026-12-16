#!/usr/bin/env python3
"""Run worldload against a disposable PostgreSQL 16 container and verify stored rows."""

import argparse
import json
import os
import socket
import subprocess
import sys
import time
from pathlib import Path


def docker(*args, capture=False):
    return subprocess.run(["docker", *args], check=True, text=True, capture_output=capture)


def reachable(host, port):
    try:
        with socket.create_connection((host, port), timeout=0.3):
            return True
    except OSError:
        return False


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--worldload", required=True)
    parser.add_argument("--server", required=True)
    parser.add_argument("--content", required=True)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--sessions", default=24, type=int)
    parser.add_argument("--warmup", default="2s")
    parser.add_argument("--duration", default="15s")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    image = os.environ.get("POSTGRES_IMAGE", "postgres:16")
    container = None
    try:
        container = docker(
            "run", "--detach", "--rm", "--publish", "127.0.0.1::5432",
            "--env", "POSTGRES_PASSWORD=phase1_test_only", image, capture=True,
        ).stdout.strip()
        deadline = time.monotonic() + 35
        while time.monotonic() < deadline:
            ready = subprocess.run(["docker", "exec", container, "pg_isready", "-h", "127.0.0.1", "-U", "postgres", "-q"])
            if ready.returncode == 0:
                break
            time.sleep(0.3)
        else:
            raise RuntimeError("temporary PostgreSQL did not become ready")
        bindings = docker("port", container, "5432", capture=True).stdout.strip().splitlines()
        addresses = []
        for binding in bindings:
            host, port = binding.rsplit(":", 1)
            addresses.append((host.strip("[]"), int(port)))
        container_ip = docker("inspect", "--format", "{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}",
                              container, capture=True).stdout.strip()
        if container_ip:
            addresses.append((container_ip, 5432))
        address = next(((host, port) for host, port in addresses if reachable(host, port)), None)
        if address is None:
            raise RuntimeError("temporary PostgreSQL has no reachable TCP address")
        version = docker("exec", container, "psql", "-XAt", "-U", "postgres", "-c",
                         "SHOW server_version", capture=True).stdout.strip()
        if not version.startswith("16."):
            raise RuntimeError(f"expected PostgreSQL 16, received {version}")
        print(f"Temporary PostgreSQL {version}", flush=True)
        host, port = address
        url = f"postgres://postgres:phase1_test_only@{host}:{port}/postgres?sslmode=disable"
        output = args.output.resolve()
        output.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run([
            str(Path(args.worldload).resolve()), "-server", str(Path(args.server).resolve()),
            "-content", str(Path(args.content).resolve()), "-database-url", url,
            "-sessions", str(args.sessions), "-warmup", args.warmup, "-duration", args.duration,
            "-output", str(output),
        ], cwd=root, check=True)
        report = json.loads(output.read_text())
        if report.get("persistence") != "postgres" or not report["server"].get("checkpoints"):
            raise RuntimeError("worldload did not report PostgreSQL checkpoint metrics")

        def scalar(sql):
            return int(docker("exec", container, "psql", "-XAt", "-U", "postgres", "-c", sql, capture=True).stdout.strip())

        characters = scalar("SELECT count(*) FROM characters")
        checkpoints = scalar("SELECT count(*) FROM position_checkpoints")
        revision = scalar("SELECT coalesce(max(revision), 0) FROM characters")
        if characters != report["sessions"]:
            raise RuntimeError(f"expected {report['sessions']} stored characters, received {characters}")
        if checkpoints <= 0 or revision <= 0:
            raise RuntimeError(f"expected stored checkpoints, received {checkpoints} rows, max revision {revision}")
        print(f"PASS PostgreSQL world load {report['sessions']} sessions: "
              f"{characters} characters, {checkpoints} checkpoints, max revision {revision}", flush=True)
    finally:
        if container is not None:
            subprocess.run(["docker", "stop", "--time", "2", container],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as exc:
        print(f"FAIL PostgreSQL world load: {exc}", file=sys.stderr)
        sys.exit(1)
