"""Run the Go world and two Godot clients, interrupting one actual TCP connection."""

import argparse
import asyncio
import json
import os
import re
import shutil
import time
from pathlib import Path


class InterruptibleLink:
    def __init__(self, upstream_port, upstream_host="127.0.0.1"):
        self.upstream_port = upstream_port
        self.upstream_host = upstream_host
        self.enabled = True
        self.writers = set()

    async def forward(self, reader, client):
        upstream = None
        self.writers.add(client)
        try:
            if not self.enabled:
                return
            server_reader, upstream = await asyncio.open_connection(self.upstream_host, self.upstream_port)
            self.writers.add(upstream)
            if not self.enabled:
                return
            tasks = [
                asyncio.create_task(self.copy(reader, upstream)),
                asyncio.create_task(self.copy(server_reader, client)),
            ]
            try:
                await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
            finally:
                for task in tasks:
                    task.cancel()
                await asyncio.gather(*tasks, return_exceptions=True)
        except OSError:
            pass
        finally:
            for writer in (client, upstream):
                if writer is not None:
                    self.writers.discard(writer)
                    writer.transport.abort()

    @staticmethod
    async def copy(reader, writer):
        while data := await reader.read(8192):
            writer.write(data)
            await writer.drain()

    def interrupt(self):
        self.enabled = False
        for writer in tuple(self.writers):
            writer.transport.abort()

    async def before_interrupt(self):
        pass

    async def metrics(self):
        return None

    async def close(self):
        pass


async def until(read, processes, description, timeout=15):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        result = read()
        if result is not None:
            return result
        for label, process in processes.items():
            if process.returncode is not None:
                raise RuntimeError(f"{label} exited with {process.returncode} while waiting for {description}")
        await asyncio.sleep(0.02)
    raise RuntimeError(f"timed out waiting for {description}")


async def check(args, output, link_factory=None):
    processes = {}
    proxy = None
    link = None

    async def launch(label, command):
        environment = os.environ.copy()
        environment.pop("DATABASE_URL", None)
        with (output / f"{label}.log").open("w") as log:
            processes[label] = await asyncio.create_subprocess_exec(
                *command, stdout=log, stderr=asyncio.subprocess.STDOUT, env=environment,
            )

    def receipt(name):
        file = output / f"{name}.json"
        if file.is_file():
            return json.loads(file.read_text(encoding="utf-8"))
        return None

    def server_port(label):
        log = (output / f"{label}.log").read_text(encoding="utf-8")
        result = re.search(r"listening on 127\.0\.0\.1:(\d+)", log)
        return int(result.group(1)) if result else None

    def check_one(condition, message):
        if not condition:
            raise RuntimeError(message)

    async def launch_client(role, address):
        mode = [] if args.windowed else ["--headless"]
        touch = ["--touch-move"] if getattr(args, "touch", False) and role == "mover" else []
        url_option = "--entry-url" if touch else "--world-url"
        await launch(role, [
            args.godot, *mode, "--audio-driver", "Dummy", "--max-fps", "60", "--path", args.project,
            "--script", "res://tests/multiplayer_smoke.gd", "--",
            url_option, f"ws://127.0.0.1:{address}/world",
            "--probe-role", role, "--probe-dir", str(output), *touch,
        ])

    async def check_client_exit(label, timeout):
        exit_code = await asyncio.wait_for(processes[label].wait(), timeout=timeout)
        log = (output / f"{label}.log").read_text(encoding="utf-8")
        check_one(exit_code == 0 and not re.search(r"SCRIPT ERROR|^ERROR:", log, re.MULTILINE), f"{label} reported a Godot error")

    try:
        begun = time.monotonic()
        await launch("server", [args.server, "-addr", "127.0.0.1:0", "-content", args.content])
        port = await until(lambda: server_port("server"), processes, "server listen address", 6)
        link = await link_factory(port) if link_factory else InterruptibleLink(port)
        proxy = await asyncio.start_server(link.forward, "127.0.0.1", 0)
        proxy_port = proxy.sockets[0].getsockname()[1]
        for role, target in (("mover", proxy_port), ("observer", port)):
            await launch_client(role, target)

        edge = await until(lambda: both(receipt("mover-edge"), receipt("observer-edge")), processes, "both clients see the map edge")
        await link.before_interrupt()
        cut_at = time.monotonic()
        link.interrupt()
        offline = await until(lambda: receipt("observer-offline"), processes, "observer removes disconnected player")
        offline_at = time.monotonic()
        link.enabled = True
        restored_at = time.monotonic()
        resumed = await until(
            lambda: both(receipt("mover-resumed"), receipt("observer-resumed")),
            {"server": processes["server"]}, "both clients see the resumed player",
        )
        seen_at = time.monotonic()
        finished = await until(
            lambda: both(receipt("mover-done"), receipt("observer-done")),
            {"server": processes["server"]}, "both clients confirm movement after resume",
        )
        for label in ("mover", "observer"):
            await check_client_exit(label, 5)

        mover_edge, observer_edge = edge
        mover_resumed, observer_resumed = resumed
        check_one(mover_edge["client_id"] != observer_edge["client_id"], "clients share a player ID")
        check_one(offline["player_count"] == 1, "observer did not see exactly one connected player")
        for state in (*edge, *resumed, *finished):
            check_one(state["player_id"] == mover_edge["player_id"], "player ID changed")
            check_one(state["instance_id"] == mover_edge["instance_id"], "clients are in different instances")
            check_one(state["player_count"] == 2, "snapshot did not contain both clients")
        check_one(mover_edge["position"] == observer_edge["position"] == mover_resumed["position"] == observer_resumed["position"],
                  "authoritative edge and resumed positions disagree")
        check_one(mover_resumed["generation"] == mover_edge["generation"] + 1, "mover did not obtain a new connection generation")
        check_one(observer_resumed["generation"] == observer_edge["generation"], "observer's connection was interrupted")

        mismatch = json.loads(Path(args.content).read_text(encoding="utf-8"))
        mismatch["content_version"] = ("1" if mismatch["content_version"] == "0" * 64 else "0") * 64
        mismatch_path = output / "mismatched-map.json"
        mismatch_path.write_text(json.dumps(mismatch), encoding="utf-8")
        await launch("mismatch-server", [args.server, "-addr", "127.0.0.1:0", "-content", str(mismatch_path)])
        mismatch_port = await until(lambda: server_port("mismatch-server"), {"mismatch-server": processes["mismatch-server"]},
                                    "mismatched server listen address", 6)
        await launch_client("mismatch", mismatch_port)
        await check_client_exit("mismatch", 15)

        report = {
            "result": "pass",
            "mode": "windowed" if args.windowed else "headless",
            "input": "simulated_touch" if getattr(args, "touch", False) else "keyboard_action",
            "content_mismatch_rejected": True,
            "press_to_authoritative_motion_ms": receipt("mover-first-motion")["press_to_snapshot_ms"],
            "release": receipt("mover-stop"),
            "cut_to_observed_removal_ms": round((offline_at - cut_at) * 1000),
            "route_restore_to_observed_resume_ms": round((seen_at - restored_at) * 1000),
            "total_seconds": round(time.monotonic() - begun, 3),
            "edge": edge, "offline": offline, "resumed": resumed, "after_resume": finished,
        }
        impairment = await link.metrics()
        if impairment is not None:
            report["network_impairment"] = impairment
        (output / "result.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        print(f"PASS two Godot clients: disconnect observed in {report['cut_to_observed_removal_ms']} ms, "
              f"resume observed in {report['route_restore_to_observed_resume_ms']} ms")
        print(output / "result.json")
        return report
    finally:
        if link is not None:
            link.interrupt()
        if proxy is not None:
            proxy.close()
            await proxy.wait_closed()
        if link is not None:
            await link.close()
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


def both(left, right):
    if left is not None and right is not None:
        return left, right
    return None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", required=True)
    parser.add_argument("--project", required=True)
    parser.add_argument("--server", required=True)
    parser.add_argument("--content", required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--windowed", action="store_true")
    parser.add_argument("--touch", action="store_true", help="use injected screen-touch events for the mover")
    args = parser.parse_args()
    args.godot = shutil.which(args.godot) or args.godot
    args.output.mkdir(parents=True, exist_ok=True)
    name = f"{time.time_ns()}-{os.getpid()}"
    output = (args.output / name).resolve()
    output.mkdir()
    try:
        asyncio.run(check(args, output))
    except (OSError, RuntimeError, asyncio.TimeoutError) as exc:
        for log in sorted(output.glob("*.log")):
            print(f"--- {log.name} ---\n{log.read_text(encoding='utf-8')[-4000:]}")
        parser.exit(1, f"FAIL {exc}. Evidence in {output}\n")


if __name__ == "__main__":
    main()
