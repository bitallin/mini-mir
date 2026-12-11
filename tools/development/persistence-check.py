"""Run database and two-client restart tests against a disposable PostgreSQL container."""

import argparse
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
    parser = argparse.ArgumentParser()
    parser.add_argument("--go", required=True)
    parser.add_argument("--python", required=True)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--project", required=True)
    parser.add_argument("--server", required=True)
    parser.add_argument("--content", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--windowed", action="store_true")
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
            raise RuntimeError("temporary PostgreSQL has no reachable TCP address from the test process")
        version = docker("exec", container, "psql", "-XAt", "-U", "postgres", "-c", "SHOW server_version", capture=True).stdout.strip()
        if not version.startswith("16."):
            raise RuntimeError(f"expected PostgreSQL 16, received {version}")
        print(f"Temporary PostgreSQL {version}", flush=True)

        host, port = address
        url = f"postgres://postgres:phase1_test_only@{host}:{port}/postgres?sslmode=disable"
        environment = os.environ.copy()
        environment["MINI_LEGEND_TEST_DATABASE_URL"] = url
        environment["DATABASE_URL"] = url
        environment["GOTOOLCHAIN"] = "go1.27.5"
        environment["MINI_LEGEND_TEST_SERVER"] = str(Path(args.server).resolve())
        environment["MINI_LEGEND_TEST_CONTENT"] = str(Path(args.content).resolve())
        go = str(Path(args.go).resolve()) if "/" in args.go else args.go
        # A newly created database may reuse the same address, so cached Go results are unsafe here.
        subprocess.run([go, "test", "-race", "-count=1", "-tags=integration", "-v", "./..."],
                       cwd=root / "apps/server", env=environment, check=True)
        command = [
            args.python, str(root / "tools/multiplayer/restart_check.py"),
            "--godot", args.godot, "--project", args.project, "--server", args.server,
            "--content", args.content, "--output", args.output,
        ]
        if args.windowed:
            command.append("--windowed")
        subprocess.run(command, cwd=root, env=environment, check=True)
        subprocess.run([*command, "--database-container", container], cwd=root, env=environment, check=True)

        log_dir = root / args.output / f"lock-loss-{time.time_ns()}"
        log_dir.mkdir(parents=True)
        log_path = log_dir / "server.log"
        with log_path.open("w") as log:
            server = subprocess.Popen([args.server, "-addr", "127.0.0.1:0", "-content", args.content],
                                      cwd=root, env=environment, stdout=log, stderr=subprocess.STDOUT)
        try:
            deadline = time.monotonic() + 8
            while time.monotonic() < deadline:
                if "listening on " in log_path.read_text():
                    break
                if server.poll() is not None:
                    raise RuntimeError("lock-loss server exited before listening")
                time.sleep(0.05)
            else:
                raise RuntimeError("lock-loss server did not begin listening")
            terminated = docker("exec", container, "psql", "-XAt", "-U", "postgres", "-c",
                                "SELECT pg_terminate_backend(pid) FROM pg_locks "
                                "WHERE locktype='advisory' AND granted AND pid <> pg_backend_pid()",
                                capture=True).stdout.strip()
            if terminated != "t":
                raise RuntimeError(f"expected to terminate one lock holder, received {terminated!r}")
            if server.wait(timeout=8) != 1 or "world stopped after losing its database lock" not in log_path.read_text():
                raise RuntimeError("server did not fail closed after losing its database lock")
            print("PASS server exits with failure when PostgreSQL ownership connection is terminated", flush=True)
        finally:
            if server.poll() is None:
                server.terminate()
                try:
                    server.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    server.kill()
                    server.wait()
    finally:
        if container is not None:
            subprocess.run(["docker", "stop", "--time", "2", container],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as exc:
        print(f"FAIL PostgreSQL integration: {exc}", file=sys.stderr)
        sys.exit(1)
