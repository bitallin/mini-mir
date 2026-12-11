"""Exercise the real two-client flow through isolated Linux netem profiles."""

import argparse
import asyncio
import json
import os
import re
import shutil
import socket
import statistics
import subprocess
import sys
import time
from pathlib import Path

from check import InterruptibleLink, check


PROFILES = (
    ("rtt40", 40, 0.0),
    ("rtt150", 150, 0.0),
    ("rtt300", 300, 0.0),
    ("rtt150-loss1", 150, 1.0),
    ("rtt150-loss5", 150, 5.0),
)
IMAGE = "mini-legend-netem:phase1"


async def docker(*arguments, timeout=20):
    process = await asyncio.create_subprocess_exec(
        "docker", *arguments, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE,
    )
    try:
        stdout, stderr = await asyncio.wait_for(process.communicate(), timeout=timeout)
    except asyncio.TimeoutError:
        process.kill()
        await process.wait()
        raise RuntimeError(f"docker {arguments[0]} timed out")
    if process.returncode:
        raise RuntimeError(f"docker {arguments[0]} failed: {stderr.decode(errors='replace').strip()}")
    return stdout.decode().strip()


class NetemLink(InterruptibleLink):
    def __init__(self, port, rtt_ms, loss, output):
        super().__init__(7777)
        self.server_port = port
        self.rtt_ms = rtt_ms
        self.loss = loss
        self.output = output
        self.container = None
        self.exec_process = None
        self.relay = None
        self.backend = InterruptibleLink(port)
        self.baseline = None
        self.rtt_samples = []

    async def start(self):
        try:
            # NET_ADMIN is confined to this disposable container's network namespace.
            self.container = await docker("run", "--detach", "--cap-add", "NET_ADMIN", IMAGE)
            self.upstream_host = await docker("inspect", "--format",
                                              "{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}", self.container)
            if not self.upstream_host:
                raise RuntimeError("netem container has no bridge address")
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as route:
                route.connect((self.upstream_host, 7777))
                host = route.getsockname()[0]
            if host.startswith("127."):
                raise RuntimeError("netem container requires a reachable Linux bridge address")

            async def forward_back(reader, writer):
                peer = writer.get_extra_info("peername")
                if not peer or peer[0] != self.upstream_host:
                    writer.transport.abort()
                    return
                await self.backend.forward(reader, writer)

            self.relay = await asyncio.start_server(forward_back, host, 0)
            relay_port = self.relay.sockets[0].getsockname()[1]
            with (self.output / "netem.log").open("w") as log:
                self.exec_process = await asyncio.create_subprocess_exec(
                    "docker", "exec", self.container, "python3", "/usr/local/bin/netem_proxy.py",
                    "--host", host, "--port", str(relay_port), "--delay-ms", str(self.rtt_ms // 2),
                    "--loss-percent", str(self.loss), stdout=log, stderr=asyncio.subprocess.STDOUT,
                )
            deadline = time.monotonic() + 10
            while time.monotonic() < deadline:
                if self.exec_process.returncode is not None:
                    raise RuntimeError("netem relay exited; inspect netem.log")
                try:
                    _, writer = await asyncio.wait_for(asyncio.open_connection(self.upstream_host, 7777), timeout=0.3)
                    writer.close()
                    await writer.wait_closed()
                    break
                except (OSError, asyncio.TimeoutError):
                    await asyncio.sleep(0.1)
            else:
                raise RuntimeError("netem relay did not become reachable")
            self.rtt_samples = json.loads(await docker("exec", self.container, "python3", "/usr/local/bin/netem_proxy.py",
                                                       "--probe", timeout=25))
            self.baseline = await self.stats()
            options = self.baseline.get("options", {})
            delay = options.get("delay", {}).get("delay", 0)
            loss = options.get("loss-random", {}).get("loss", 0)
            if abs(delay - self.rtt_ms / 2000) > 0.001 or abs(loss - self.loss / 100) > 0.0001:
                raise RuntimeError(f"netem parameters do not match the requested profile: {options}")
            if statistics.median(self.rtt_samples) < self.rtt_ms * 0.8:
                raise RuntimeError(f"measured TCP echo RTT is shorter than the requested impairment: {self.rtt_samples}")
            return self
        except BaseException:
            await self.close()
            raise

    async def stats(self):
        result = json.loads(await docker("exec", self.container, "tc", "-s", "-j", "qdisc", "show", "dev", "lo"))
        if len(result) != 1 or result[0].get("kind") != "netem":
            raise RuntimeError(f"unexpected loopback qdisc: {result}")
        return result[0]

    async def before_interrupt(self):
        if not self.loss:
            return
        # Require a real kernel drop while the clients are running, not just a configured rate.
        deadline = time.monotonic() + 20
        while time.monotonic() < deadline:
            current = await self.stats()
            if current["drops"] > self.baseline["drops"]:
                return
            await asyncio.sleep(0.5)
        raise RuntimeError("netem was configured for loss but recorded no drops during the client run")

    async def metrics(self):
        stats = await self.stats()
        return {
            "configured_middle_hop_rtt_ms": self.rtt_ms,
            "configured_packet_loss_percent_each_direction": self.loss,
            "middle_hop_echo_rtt_ms": self.rtt_samples,
            "middle_hop_echo_median_ms": round(statistics.median(self.rtt_samples), 1),
            "packets_during_clients": stats["packets"] - self.baseline["packets"],
            "drops_during_clients": stats["drops"] - self.baseline["drops"],
            "qdisc": "netem on a separate container's loopback TCP hop",
        }

    async def close(self):
        self.interrupt()
        self.backend.interrupt()
        if self.relay is not None:
            self.relay.close()
            await self.relay.wait_closed()
        if self.container is not None:
            try:
                await docker("rm", "-f", self.container)
            finally:
                self.container = None
        if self.exec_process is not None:
            try:
                await asyncio.wait_for(self.exec_process.wait(), timeout=5)
            except asyncio.TimeoutError:
                self.exec_process.kill()
                await self.exec_process.wait()


async def run(args, output):
    results = []
    for name, rtt, loss in PROFILES:
        if args.profile and name not in args.profile:
            continue
        for sample in range(1, args.samples + 1):
            sample_dir = output / name / str(sample)
            sample_dir.mkdir(parents=True)
            print(f"PROFILE {name} sample {sample}/{args.samples}", flush=True)

            async def link_factory(port):
                return await NetemLink(port, rtt, loss, sample_dir).start()

            report = await check(args, sample_dir, link_factory)
            results.append({
                "profile": name,
                "sample": sample,
                "press_to_authoritative_motion_ms": report["press_to_authoritative_motion_ms"],
                "release": report["release"],
                "cut_to_observed_removal_ms": report["cut_to_observed_removal_ms"],
                "route_restore_to_observed_resume_ms": report["route_restore_to_observed_resume_ms"],
                "peak_unacknowledged_input_sequences": report["edge"][0]["peak_unacknowledged_input_sequences"],
                "peak_snapshot_avatar_gap_m": report["edge"][0]["peak_snapshot_avatar_gap_m"],
                "network_impairment": report["network_impairment"],
                "details": str(sample_dir.relative_to(output) / "result.json"),
            })
    summary = {"result": "pass", "samples_per_profile": args.samples, "samples": results}
    (output / "summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(f"PASS {len(results)} weak-network samples; evidence in {output / 'summary.json'}", flush=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", required=True)
    parser.add_argument("--project", required=True)
    parser.add_argument("--server", required=True)
    parser.add_argument("--content", required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--samples", type=int, default=1)
    parser.add_argument("--profile", action="append", choices=[profile[0] for profile in PROFILES],
                        help="run only this profile (repeat the option to select several)")
    parser.add_argument("--windowed", action="store_true")
    args = parser.parse_args()
    if args.samples < 1:
        parser.error("--samples must be positive")
    args.godot = shutil.which(args.godot) or args.godot
    output = (args.output / f"{time.time_ns()}-{os.getpid()}").resolve()
    output.mkdir(parents=True)
    context = Path(__file__).resolve().parent
    base_image = os.getenv("NETEM_BASE_IMAGE", "python:3.12-slim-bookworm")
    with (output / "image-build.log").open("w") as log:
        build = subprocess.run(["docker", "build", "-f", str(context / "netem.Dockerfile"), "-t", IMAGE,
                                "--build-arg", f"PYTHON_BASE={base_image}", str(context)], stdout=log, stderr=subprocess.STDOUT)
    if build.returncode:
        parser.exit(1, f"FAIL building netem image; evidence in {output / 'image-build.log'}\n")
    try:
        asyncio.run(run(args, output))
    except (OSError, RuntimeError, asyncio.TimeoutError, subprocess.SubprocessError) as exc:
        for log in sorted(output.rglob("*.log")):
            if log.name != "image-build.log":
                print(f"--- {log.relative_to(output)} ---\n{log.read_text(encoding='utf-8')[-2000:]}")
        parser.exit(1, f"FAIL {exc}. Evidence in {output}\n")


if __name__ == "__main__":
    main()
