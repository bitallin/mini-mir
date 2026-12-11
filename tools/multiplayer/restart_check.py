"""Restart the Go world after a process crash or an isolated PostgreSQL outage."""

import argparse
import asyncio
import json
import os
import re
import shutil
import time
from pathlib import Path

from check import both, until


async def check(args, output):
    processes = {}
    database_paused = False

    async def launch(label, command):
        with (output / f"{label}.log").open("w") as log:
            processes[label] = await asyncio.create_subprocess_exec(
                *command, stdout=log, stderr=asyncio.subprocess.STDOUT
            )

    def receipt(name):
        path = output / f"{name}.json"
        return json.loads(path.read_text(encoding="utf-8")) if path.is_file() else None

    def listening(label):
        log = (output / f"{label}.log").read_text(encoding="utf-8")
        match = re.search(r"listening on 127\.0\.0\.1:(\d+)", log)
        return int(match.group(1)) if match else None

    def require(condition, message):
        if not condition:
            raise RuntimeError(message)

    async def docker(*command):
        process = await asyncio.create_subprocess_exec(
            "docker", *command, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE,
        )
        stdout, stderr = await asyncio.wait_for(process.communicate(), timeout=10)
        require(process.returncode == 0, f"docker {command[0]} failed: {stderr.decode().strip()}")
        return stdout.decode().strip()

    try:
        started = time.monotonic()
        await launch("server-before", [args.server, "-addr", "127.0.0.1:0", "-content", args.content])
        port = await until(lambda: listening("server-before"), processes, "persistent server", 8)
        require("PostgreSQL character persistence enabled" in (output / "server-before.log").read_text(),
                "server did not enable PostgreSQL")
        for role in ("mover", "observer"):
            mode = [] if args.windowed else ["--headless"]
            await launch(role, [
                args.godot, *mode, "--audio-driver", "Dummy", "--max-fps", "60", "--path", args.project,
                "--script", "res://tests/persistence_smoke.gd", "--",
                "--world-url", f"ws://127.0.0.1:{port}/world",
                "--probe-role", role, "--probe-dir", str(output),
            ])

        alive = {"server-before": processes["server-before"], "mover": processes["mover"], "observer": processes["observer"]}
        saved = await until(lambda: both(receipt("mover-saved"), receipt("observer-saved")), alive, "committed position on both clients")
        (output / "begin-unsaved.json").write_text("{}", encoding="utf-8")
        unsaved = await until(lambda: receipt("mover-unsaved"), alive, "uncommitted movement")
        require(unsaved["position"][0] < saved[0]["position"][0], "mover did not move after checkpoint")
        require(unsaved["checkpoint"] == saved[0]["checkpoint"], "checkpoint advanced before interruption")

        fault_at = time.monotonic()
        if args.database_container:
            await docker("pause", args.database_container)
            database_paused = True
            code = await asyncio.wait_for(processes["server-before"].wait(), timeout=12)
            require(code == 1 and "world stopped after losing its database lock" in
                    (output / "server-before.log").read_text(),
                    f"world did not fail closed after database outage: {code}")
        else:
            processes["server-before"].kill()
            code = await processes["server-before"].wait()
            require(code == -9, f"server did not exit via SIGKILL: {code}")
        down = await until(lambda: both(receipt("mover-down"), receipt("observer-down")),
                           {"mover": processes["mover"], "observer": processes["observer"]}, "both clients detect server failure")
        pause_ms = None
        if database_paused:
            await docker("unpause", args.database_container)
            database_paused = False
            pause_ms = round((time.monotonic() - fault_at) * 1000)
            # Wait for PostgreSQL to process the dead world's connections before takeover.
            deadline = time.monotonic() + 8
            while time.monotonic() < deadline:
                locks = await docker("exec", args.database_container, "psql", "-XAt", "-U", "postgres", "-c",
                                     "SELECT count(*) FROM pg_locks WHERE locktype='advisory' AND granted")
                if locks == "0":
                    break
                await asyncio.sleep(0.1)
            else:
                raise RuntimeError("old world did not release its database ownership lock")
        await launch("server-after", [args.server, "-addr", f"127.0.0.1:{port}", "-content", args.content])
        await until(lambda: listening("server-after"), {"server-after": processes["server-after"]}, "restarted persistent server", 8)
        require("PostgreSQL character persistence enabled" in (output / "server-after.log").read_text(),
                "restarted server did not enable PostgreSQL")
        restored = await until(lambda: both(receipt("mover-restored"), receipt("observer-restored")),
                               {"server-after": processes["server-after"]}, "both clients restore positions", 20)
        recovery_ms = round((time.monotonic() - fault_at) * 1000)
        finished = await until(lambda: both(receipt("mover-done"), receipt("observer-done")),
                               {"server-after": processes["server-after"]}, "movement after server restart")
        for label in ("mover", "observer"):
            status = await asyncio.wait_for(processes[label].wait(), timeout=5)
            log = (output / f"{label}.log").read_text(encoding="utf-8")
            require(status == 0 and not re.search(r"SCRIPT ERROR|^ERROR:", log, re.MULTILINE),
                    f"{label} failed, status {status}")

        original_mover, original_observer = saved
        resumed_mover, resumed_observer = restored
        require(original_mover["id"] == resumed_mover["id"] == resumed_observer["id"], "mover ID changed")
        require(original_observer["self_id"] == resumed_observer["self_id"], "observer ID changed")
        require(original_mover["instance_id"] != resumed_mover["instance_id"], "world instance was not replaced")
        require(resumed_mover["instance_id"] == resumed_observer["instance_id"], "clients resumed into different worlds")
        require(original_mover["position"] == resumed_mover["position"] == resumed_observer["position"],
                "last committed position was not restored")
        require(original_mover["checkpoint"] == resumed_mover["checkpoint"], "checkpoint revision changed across restart")

        report = {
            "result": "pass",
            "mode": "windowed" if args.windowed else "headless",
            "termination": "database pause and ownership loss" if args.database_container else "SIGKILL",
            "server_exit_code": code,
            "saved_before_crash": saved,
            "unsaved_before_crash": unsaved,
            "clients_offline": down,
            "restored_after_restart": restored,
            "post_restart_movement": finished,
            "fault_to_both_clients_restored_ms": recovery_ms,
            "total_seconds": round(time.monotonic() - started, 3),
        }
        if pause_ms is not None:
            report["database_pause_ms"] = pause_ms
        else:
            report["crash_to_both_clients_restored_ms"] = recovery_ms
        (output / "result.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        print(f"PASS two clients restored the last committed position after {report['termination']} in {recovery_ms} ms")
        print(output / "result.json")
    finally:
        if database_paused:
            await docker("unpause", args.database_container)
        for process in processes.values():
            if process.returncode is None:
                try:
                    process.terminate()
                except ProcessLookupError:
                    pass
                try:
                    await asyncio.wait_for(process.wait(), timeout=3)
                except asyncio.TimeoutError:
                    if process.returncode is None:
                        process.kill()
                    await process.wait()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", required=True)
    parser.add_argument("--project", required=True)
    parser.add_argument("--server", required=True)
    parser.add_argument("--content", required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--windowed", action="store_true")
    parser.add_argument("--database-container", help="pause this disposable PostgreSQL container instead of killing the server")
    args = parser.parse_args()
    if not os.getenv("DATABASE_URL"):
        parser.error("DATABASE_URL is required for the persistent-world test")
    args.godot = shutil.which(args.godot) or args.godot
    args.output.mkdir(parents=True, exist_ok=True)
    output = (args.output / f"{time.time_ns()}-{os.getpid()}").resolve()
    output.mkdir()
    try:
        asyncio.run(check(args, output))
    except (OSError, RuntimeError, asyncio.TimeoutError) as exc:
        for log in sorted(output.glob("*.log")):
            print(f"--- {log.name} ---\n{log.read_text(encoding='utf-8')[-4000:]}")
        parser.exit(1, f"FAIL {exc}. Evidence in {output}\n")


if __name__ == "__main__":
    main()
