"""Run the Phase 3 combat slice against the real Go world and Godot client.

Scenarios share one installed client build and freshly launched servers:

* hud       touch HUD layout and input matrix across aspect and notch cases
* solo      entry, safe-zone denial, gate route, telegraph/dodge, first hit,
            hold-to-kill, death, respawn and recovery through normal input
* duo       two clients hit the same authoritative monster and compare events
* target    screen-tap / card-release manual targeting overrides auto-nearest
* reconnect one client loses TCP mid-encounter through a cuttable proxy
* visual    windowed Compatibility captures and frame-time sampling

Every scenario writes raw logs, JSON receipts, server metrics and client peak
RSS under --output. Exit code is non-zero on any failed check or missing log.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import platform
import re
import shutil
import signal
import struct
import sys
import time
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

ERROR_RE = re.compile(r"SCRIPT ERROR|^ERROR:|^Parse Error:", re.MULTILINE)
PORT_RE = re.compile(r"listening on 127\.0\.0\.1:(\d+)")


class ScenarioError(RuntimeError):
    pass


async def read_text(path: Path) -> str:
    for _ in range(10):
        try:
            return path.read_text(encoding="utf-8", errors="replace")
        except FileNotFoundError:
            await asyncio.sleep(0.02)
    return ""


async def peak_rss_kib(process: asyncio.subprocess.Process) -> int:
    peak = 0
    pid = process.pid
    while process.returncode is None:
        try:
            status = Path(f"/proc/{pid}/status").read_text(encoding="utf-8")
            for line in status.splitlines():
                if line.startswith("VmHWM:"):
                    peak = max(peak, int(line.split()[1]))
                    break
                if line.startswith("VmRSS:"):
                    peak = max(peak, int(line.split()[1]))
        except (FileNotFoundError, ProcessLookupError, ValueError):
            pass
        await asyncio.sleep(0.04)
    return peak


def process_rss_kib(pid: int) -> dict:
    result = {}
    try:
        status = Path(f"/proc/{pid}/status").read_text(encoding="utf-8")
        for line in status.splitlines():
            if line.startswith("VmHWM:") or line.startswith("VmRSS:"):
                key = line.split(":")[0].strip().lower()
                result[key + "_kib"] = int(line.split()[1])
    except (FileNotFoundError, ProcessLookupError, ValueError):
        pass
    return result


def client_env(output: Path, label: str) -> dict:
    env = os.environ.copy()
    env.pop("DATABASE_URL", None)
    env["GODOT_SILENCE_ROOT_WARNING"] = "1"
    config_dir = output / "settings"
    config_dir.mkdir(parents=True, exist_ok=True)
    env["MINI_LEGEND_AUDIO_CONFIG"] = str(config_dir / f"{label}-audio.cfg")
    env["MINI_LEGEND_FEEDBACK_CONFIG"] = str(config_dir / f"{label}-feedback.cfg")
    return env


class Server:
    def __init__(self, args, output: Path, label: str):
        self.args = args
        self.output = output
        self.label = label
        self.log_path = output / f"{label}-server.log"
        self.proc: asyncio.subprocess.Process | None = None
        self.port = 0
        self.log_file = None

    async def start(self) -> None:
        self.log_file = self.log_path.open("w", encoding="utf-8")
        self.proc = await asyncio.create_subprocess_exec(
            self.args.server, "-addr", "127.0.0.1:0", "-content", self.args.content,
            "-map", "map.nightfall_ashroad",
            stdout=self.log_file, stderr=asyncio.subprocess.STDOUT,
            env={k: v for k, v in os.environ.items() if k != "DATABASE_URL"},
        )
        deadline = time.monotonic() + 6.0
        while time.monotonic() < deadline:
            if self.proc.returncode is not None:
                raise ScenarioError(f"{self.label}: server exited early with {self.proc.returncode}")
            match = PORT_RE.search(await read_text(self.log_path))
            if match:
                self.port = int(match.group(1))
                return
            await asyncio.sleep(0.02)
        raise ScenarioError(f"{self.label}: server did not report its listen address")

    async def fetch_metrics(self) -> dict:
        if not self.port:
            return {}
        try:
            def fetch():
                with urllib.request.urlopen(f"http://127.0.0.1:{self.port}/metrics", timeout=2.0) as response:
                    return json.loads(response.read().decode("utf-8"))
            return await asyncio.to_thread(fetch)
        except Exception as error:  # noqa: BLE001 - metrics are evidence, not a gate
            return {"error": str(error)}

    async def stop(self) -> dict:
        evidence = {}
        if self.proc is not None:
            evidence["metrics"] = await self.fetch_metrics()
            evidence["process"] = process_rss_kib(self.proc.pid)
            if self.proc.returncode is None:
                self.proc.terminate()
                try:
                    await asyncio.wait_for(self.proc.wait(), timeout=5.0)
                except asyncio.TimeoutError:
                    self.proc.kill()
                    await self.proc.wait()
        if self.log_file is not None:
            self.log_file.close()
        log = await read_text(self.log_path)
        if ERROR_RE.search(log):
            raise ScenarioError(f"{self.label}: server log contains errors:\n{log[-800:]}")
        return evidence


async def run_client(godot_args: list[str], log_path: Path, env: dict, timeout: float) -> dict:
    log_path.parent.mkdir(parents=True, exist_ok=True)
    with log_path.open("w", encoding="utf-8") as log:
        proc = await asyncio.create_subprocess_exec(
            *godot_args, stdout=log, stderr=asyncio.subprocess.STDOUT, env=env,
        )
        watcher = asyncio.create_task(peak_rss_kib(proc))
        try:
            code = await asyncio.wait_for(proc.wait(), timeout=timeout)
        except asyncio.TimeoutError:
            proc.kill()
            await proc.wait()
            watcher.cancel()
            raise ScenarioError(f"{log_path.name}: client timed out after {timeout}s")
        peak = await watcher
    log = await read_text(log_path)
    if code != 0:
        raise ScenarioError(f"{log_path.name}: client exited {code}\n{log[-1200:]}")
    if ERROR_RE.search(log):
        raise ScenarioError(f"{log_path.name}: client log contains errors\n{log[-1600:]}")
    return {"exit_code": code, "peak_rss_kib": peak, "log": log_path.name, "output": log}


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ScenarioError(message)


def load_result(path: Path, label: str) -> dict:
    require(path.is_file(), f"{label}: missing result file {path}")
    data = json.loads(path.read_text(encoding="utf-8"))
    require(data.get("result") == "pass", f"{label}: result is {data.get('result')}: {data.get('errors')}")
    return data


def validate_solo(result: dict) -> dict:
    notes = result["notes"]
    telegraph = notes.get("telegraph", {})
    attack = notes.get("first_effective_attack", {})
    kill = notes.get("kill", {})
    death = notes.get("death", {})
    respawn = notes.get("respawn", {})
    require(telegraph.get("indicator_visible") is True, "solo: telegraph indicator was not visible")
    require(telegraph.get("dodge") is True and telegraph.get("dodge_audio") is True, "solo: dodge not confirmed")
    require(attack.get("press_to_hit_ms", 0) > 0, "solo: missing first effective attack timing")
    require(attack.get("server_ticks_swing_to_hit") == 4, "solo: swing impact did not land 4 ticks after start")
    require(notes.get("tap_single_swing") is True, "solo: quick tap repeated swings")
    require(kill.get("hits_landed", 0) >= 2 and kill.get("slash_seen") is True, "solo: kill feedback incomplete")
    require(kill.get("death_audio") is True, "solo: death audio missing")
    require(death.get("hud_alive") is False and death.get("hud_respawn_ticks", 0) > 0, "solo: death HUD missing")
    require(notes.get("low_life_before_death") is True, "solo: low-life cue missing")
    require(respawn.get("banner_seen") is True and respawn.get("clear_audio") is True, "solo: respawn feedback missing")
    require(2800 <= respawn.get("death_to_respawn_ms", 0) <= 3600, "solo: respawn wait drifted")
    return {
        "first_effective_attack": attack, "telegraph": telegraph, "kill": kill,
        "death": death, "respawn": respawn, "denial_latency_ms": notes.get("denial_latency_ms"),
        "tap_single_swing": notes.get("tap_single_swing"), "audio_cues": notes.get("audio_history", []),
    }


async def scenario_hud(args, output: Path) -> dict:
    directory = output / "hud"
    directory.mkdir(parents=True, exist_ok=True)
    cases = []
    for size in ("960x540", "1170x540", "1200x540"):
        for notch in ("", "--notch-left", "--notch-right"):
            name = f"hud-{size}-{'none' if not notch else notch.lstrip('-')}"
            command = [
                args.godot, "--headless", "--audio-driver", "Dummy", "--path", args.project,
                "--resolution", size, "--script", "res://tests/combat_hud_smoke.gd", "--",
                f"--hud-size={size}",
            ]
            if notch:
                command.append(notch)
            run = await run_client(command, directory / f"{name}.log", client_env(output, name), 30)
            require(f"PASS combat HUD {size}" in run["output"], f"{name}: missing PASS marker")
            cases.append({"viewport": size, "notch": notch or "none", "result": "pass"})
    return {"result": "pass", "cases": cases}


async def scenario_target(args, output: Path) -> dict:
    directory = output / "target"
    directory.mkdir(parents=True, exist_ok=True)
    server = Server(args, directory, "target")
    await server.start()
    try:
        url = f"ws://127.0.0.1:{server.port}/world"
        result_path = directory / "client.json"
        command = [
            args.godot, "--headless", "--audio-driver", "Dummy", "--max-fps", "60",
            "--path", args.project, "--script", "res://tests/combat_smoke.gd", "--",
            "--mode=target", f"--url={url}", f"--result={result_path}",
        ]
        run = await run_client(command, directory / "client.log", client_env(output, "target"), 60)
        evidence = await server.stop()
        result = load_result(result_path, "target")
        notes = result["notes"]
        require(notes.get("selected_target") and notes.get("selected_target") != notes.get("auto_target"),
                "target: manual target did not differ from auto focus")
        require(notes.get("selection_visible") is True, "target: HUD did not visibly lock the target")
        require(notes.get("swing_target") == notes.get("selected_target"),
                "target: swing did not use the selected target")
        require(notes.get("manual_hit") is True and notes.get("hit_target") == notes.get("selected_target"),
                "target: manual attack did not land on the selected target")
        require(notes.get("release_cleared") is True, "target: target card release did not clear selection")
        require(notes.get("death_cleared") is True, "target: killing the locked target did not clear selection")
        summary = {
            "auto_target": notes.get("auto_target"),
            "selected_target": notes.get("selected_target"),
            "selection_latency_ms": notes.get("selection_latency_ms"),
            "selection_visible": notes.get("selection_visible"),
            "swing_target": notes.get("swing_target"),
            "manual_hit": notes.get("manual_hit"),
            "release_cleared": notes.get("release_cleared"),
            "death_cleared": notes.get("death_cleared"),
            "kill_hold_ms": notes.get("kill_hold_ms"),
        }
        return {"result": "pass", "notes": summary, "client": run, "server": evidence, "raw": result}
    finally:
        if server.proc is not None and server.proc.returncode is None:
            await server.stop()


async def scenario_solo(args, output: Path) -> dict:
    directory = output / "solo"
    directory.mkdir(parents=True, exist_ok=True)
    server = Server(args, directory, "solo")
    await server.start()
    try:
        url = f"ws://127.0.0.1:{server.port}/world"
        result_path = directory / "client.json"
        command = [
            args.godot, "--headless", "--audio-driver", "Dummy", "--max-fps", "60",
            "--path", args.project, "--script", "res://tests/combat_smoke.gd", "--",
            "--mode=solo", f"--url={url}", f"--result={result_path}",
        ]
        run = await run_client(command, directory / "client.log", client_env(output, "solo"), 80)
        evidence = await server.stop()
        result = load_result(result_path, "solo")
        summary = validate_solo(result)
        return {
            "result": "pass", "notes": summary, "client": run, "server": evidence,
            "raw": result,
        }
    finally:
        if server.proc is not None and server.proc.returncode is None:
            await server.stop()


class CutProxy:
    def __init__(self, upstream_port: int):
        self.upstream_port = upstream_port
        self.server: asyncio.AbstractServer | None = None
        self.port = 0
        self.enabled = True
        self.writers: set = set()
        self.cut_at = 0.0
        self.resume_at = 0.0

    async def start(self) -> None:
        self.server = await asyncio.start_server(self._handle, "127.0.0.1", 0)
        self.port = self.server.sockets[0].getsockname()[1]

    async def _handle(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        upstream = None
        self.writers.add(writer)
        try:
            if not self.enabled:
                return
            upstream_reader, upstream = await asyncio.open_connection("127.0.0.1", self.upstream_port)
            self.writers.add(upstream)
            if not self.enabled:
                return

            async def pipe(source, sink):
                try:
                    while data := await source.read(8192):
                        sink.write(data)
                        await sink.drain()
                except (OSError, ConnectionError, asyncio.CancelledError):
                    pass

            tasks = [asyncio.create_task(pipe(reader, upstream)), asyncio.create_task(pipe(upstream_reader, writer))]
            try:
                done, pending = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
                for task in pending:
                    task.cancel()
                await asyncio.gather(*pending, return_exceptions=True)
            finally:
                for task in tasks:
                    if not task.done():
                        task.cancel()
        except OSError:
            pass
        finally:
            for item in (writer, upstream):
                if item is not None:
                    self.writers.discard(item)
                    try:
                        item.transport.abort()
                    except Exception:  # noqa: BLE001 - best effort teardown
                        pass

    def cut(self) -> None:
        self.enabled = False
        self.cut_at = time.monotonic()
        for writer in tuple(self.writers):
            try:
                writer.transport.abort()
            except Exception:  # noqa: BLE001
                pass

    def resume(self) -> None:
        self.enabled = True
        self.resume_at = time.monotonic()

    async def close(self) -> None:
        self.enabled = False
        for writer in tuple(self.writers):
            try:
                writer.transport.abort()
            except Exception:  # noqa: BLE001
                pass
        if self.server is not None:
            self.server.close()
            await self.server.wait_closed()


async def wait_for_cut(proc: asyncio.subprocess.Process, flag: Path, proxy: CutProxy, hold_seconds=0.75) -> dict:
    deadline = time.monotonic() + 25.0
    while time.monotonic() < deadline:
        if flag.exists():
            proxy.cut()
            await asyncio.sleep(hold_seconds)
            proxy.resume()
            return {"cut_wall_ms": int(time.time() * 1000), "resume_hold_ms": round(hold_seconds * 1000)}
        if proc.returncode is not None:
            return {"error": "client exited before requesting a cut"}
        await asyncio.sleep(0.02)
    return {"error": "cut flag never appeared"}


async def scenario_reconnect(args, output: Path) -> dict:
    directory = output / "reconnect"
    directory.mkdir(parents=True, exist_ok=True)
    flag = directory / "cut.flag"
    if flag.exists():
        flag.unlink()
    server = Server(args, directory, "reconnect")
    await server.start()
    proxy = CutProxy(server.port)
    await proxy.start()
    try:
        result_path = directory / "client.json"
        command = [
            args.godot, "--headless", "--audio-driver", "Dummy", "--max-fps", "60",
            "--path", args.project, "--script", "res://tests/combat_smoke.gd", "--",
            "--mode=reconnect", f"--url=ws://127.0.0.1:{proxy.port}/world",
            f"--dir={directory}", f"--result={result_path}",
        ]
        log_path = directory / "client.log"
        with log_path.open("w", encoding="utf-8") as log:
            proc = await asyncio.create_subprocess_exec(
                *command, stdout=log, stderr=asyncio.subprocess.STDOUT, env=client_env(output, "reconnect"),
            )
            watcher = asyncio.create_task(peak_rss_kib(proc))
            cut_task = asyncio.create_task(wait_for_cut(proc, flag, proxy))
            try:
                code = await asyncio.wait_for(proc.wait(), timeout=60)
            except asyncio.TimeoutError:
                proc.kill()
                await proc.wait()
                watcher.cancel()
                cut_task.cancel()
                raise ScenarioError("reconnect: client timed out")
            peak = await watcher
            cut_info = await cut_task
        log = await read_text(log_path)
        if cut_info.get("error"):
            raise ScenarioError(f"reconnect: {cut_info['error']}")
        require(code == 0, f"reconnect: client exited {code}\n{log[-1600:]}")
        require(not ERROR_RE.search(log), f"reconnect: client log contains errors\n{log[-1600:]}")
        evidence = await server.stop()
        result = load_result(result_path, "reconnect")
        before = result["notes"].get("before", {})
        after = result["notes"].get("after", {})
        require(before.get("monsters", 0) > 0 and before.get("actors", 0) > 0, "reconnect: no combat actors before cut")
        require(after.get("instance_same") is True, "reconnect: instance changed")
        require(after.get("generation", 0) > before.get("generation", 0), "reconnect: generation did not advance")
        require(after.get("hp") == before.get("hp"), "reconnect: health changed")
        require(after.get("monsters", 0) > 0 and after.get("monsters") == after.get("actors"),
                "reconnect: monster actors were not restored")
        require(after.get("swing_after_resume") is True, "reconnect: attack failed after resume")
        require(after.get("ack_action_seq", 0) > 0, "reconnect: action was not acknowledged")
        require(after.get("hud_online") is True and after.get("hud_has_self") is True, "reconnect: HUD stayed offline")
        return {
            "result": "pass",
            "before": before, "after": after, "proxy_cut": cut_info,
            "client": {"exit_code": code, "peak_rss_kib": peak, "log": log_path.name},
            "server": evidence, "raw": result,
        }
    finally:
        await proxy.close()
        if server.proc is not None and server.proc.returncode is None:
            await server.stop()


async def launch_pair(args, output: Path, directory: Path, url: str) -> tuple[dict, dict]:
    procs = {}
    files = {}
    tasks = []
    for role in ("a", "b"):
        result_path = directory / f"{role}.json"
        command = [
            args.godot, "--headless", "--audio-driver", "Dummy", "--max-fps", "60",
            "--path", args.project, "--script", "res://tests/combat_smoke.gd", "--",
            "--mode=duo", f"--role={role}", f"--url={url}", f"--dir={directory}", f"--result={result_path}",
        ]
        log_path = directory / f"{role}.log"
        files[role] = (result_path, log_path)
        log = log_path.open("w", encoding="utf-8")
        proc = await asyncio.create_subprocess_exec(
            *command, stdout=log, stderr=asyncio.subprocess.STDOUT, env=client_env(output, f"duo-{role}"),
        )
        procs[role] = (proc, log)
        tasks.append(asyncio.create_task(peak_rss_kib(proc)))
    runs = {}
    for index, role in enumerate(("a", "b")):
        proc, log = procs[role]
        try:
            code = await asyncio.wait_for(proc.wait(), timeout=70)
        except asyncio.TimeoutError:
            for other, (other_proc, _) in procs.items():
                if other_proc.returncode is None:
                    other_proc.kill()
                    await other_proc.wait()
            raise ScenarioError(f"duo-{role}: client timed out")
        peak = await tasks[index]
        log.close()
        log_path = files[role][1]
        text = await read_text(log_path)
        runs[role] = {"exit_code": code, "peak_rss_kib": peak, "log": log_path.name}
        if code != 0:
            raise ScenarioError(f"duo-{role}: client exited {code}\n{text[-1600:]}")
        if ERROR_RE.search(text):
            raise ScenarioError(f"duo-{role}: client log contains errors\n{text[-1600:]}")
    return runs, files


async def scenario_duo(args, output: Path) -> dict:
    directory = output / "duo"
    directory.mkdir(parents=True, exist_ok=True)
    for stale in directory.glob("*.flag"):
        stale.unlink()
    for name in ("a.json", "b.json"):
        path = directory / name
        if path.exists():
            path.unlink()
    server = Server(args, directory, "duo")
    await server.start()
    try:
        runs, files = await launch_pair(args, output, directory, f"ws://127.0.0.1:{server.port}/world")
        evidence = await server.stop()
        results = {role: load_result(files[role][0], f"duo-{role}") for role in ("a", "b")}
        notes = {role: results[role]["notes"] for role in ("a", "b")}
        ids = {role: notes[role]["self_id"] for role in ("a", "b")}
        require(ids["a"] != ids["b"], "duo: players share an ID")
        for role, other in (("a", "b"), ("b", "a")):
            require(notes[role].get("other_id") == ids[other], f"duo-{role}: other player id mismatch")
            require(notes[role].get("teammate_actor_seen") is True, f"duo-{role}: teammate actor not visible")
            require(notes[role].get("both_players_hit") is True, f"duo-{role}: did not observe both players hitting")
            require(set(notes[role].get("hit_sources", [])) == {ids["a"], ids["b"]},
                    f"duo-{role}: hit sources {notes[role].get('hit_sources')} do not cover both players")
            require(notes[role].get("self_alive") is True, f"duo-{role}: player died during shared kill")
            cues = notes[role].get("audio_cues", [])
            require("hit" in cues and "swing" in cues, f"duo-{role}: combat audio cues missing")
        kill_a, kill_b = notes["a"]["kill"], notes["b"]["kill"]
        require(kill_a.get("death_seq", 0) > 0 and kill_a.get("death_seq") == kill_b.get("death_seq"),
                "duo: clients disagree on the death event sequence")
        require(kill_a.get("monster_id") and kill_a.get("monster_id") == kill_b.get("monster_id"),
                "duo: clients disagree on the killed monster")
        hit_sources_equal = sorted(notes["a"].get("hit_sources", [])) == sorted(notes["b"].get("hit_sources", []))
        comparison = {
            "player_ids": ids,
            "same_death_event": True,
            "death_seq": kill_a.get("death_seq"),
            "monster_id": kill_a.get("monster_id"),
            "hit_sources_equal": hit_sources_equal,
            "first_effective_attack_ms": {
                "a": notes["a"].get("first_effective_attack", {}).get("press_to_hit_ms"),
                "b": notes["b"].get("first_effective_attack", {}).get("press_to_hit_ms"),
            },
            "hp_after_kill": {"a": notes["a"].get("self_hp"), "b": notes["b"].get("self_hp")},
        }
        return {
            "result": "pass", "comparison": comparison, "notes": notes,
            "clients": runs, "server": evidence, "raw": results,
        }
    finally:
        if server.proc is not None and server.proc.returncode is None:
            await server.stop()


def png_size(path: Path) -> tuple[int, int]:
    data = path.read_bytes()[:24]
    require(len(data) >= 24 and data[:8] == b"\x89PNG\r\n\x1a\n", f"{path.name}: not a PNG")
    width, height = struct.unpack(">II", data[16:24])
    return width, height


async def scenario_visual(args, output: Path) -> dict:
    if not os.environ.get("DISPLAY"):
        raise ScenarioError("visual evidence needs an X display; run under xvfb-run")
    results = {}
    for label, extra in (("standard", []), ("low", ["--quality=low", "--brief"])):
        directory = output / f"visual-{label}"
        shots = directory / "shots"
        if directory.exists():
            shutil.rmtree(directory)
        shots.mkdir(parents=True, exist_ok=True)
        server = Server(args, directory, f"visual-{label}")
        await server.start()
        try:
            result_path = directory / "client.json"
            quality = "low" if label == "low" else "standard"
            command = [
                args.godot, "--path", args.project, "--rendering-method", "gl_compatibility",
                "--resolution", "960x540", "--audio-driver", "Dummy", "--max-fps", "60",
                "--script", "res://tests/combat_smoke.gd", "--",
                "--mode=visual", f"--quality={quality}", f"--url=ws://127.0.0.1:{server.port}/world",
                f"--shots-dir={shots}", f"--result={result_path}", *extra,
            ]
            run = await run_client(command, directory / "client.log", client_env(output, f"visual-{label}"), 150)
            evidence = await server.stop()
            result = load_result(result_path, f"visual-{label}")
            notes = result["notes"]
            images = []
            for name in notes.get("shots", []):
                path = shots / f"{name}.png"
                require(path.is_file() and path.stat().st_size > 4096, f"visual-{label}: missing image {name}")
                width, height = png_size(path)
                require((width, height) == (960, 540), f"visual-{label}: {name} is {width}x{height}, expected 960x540")
                images.append({"name": name, "bytes": path.stat().st_size, "size": [width, height]})
            require(len(images) >= (7 if label == "low" else 9), f"visual-{label}: expected enough snapshots")
            require(notes.get("frame_time", {}).get("count", 0) >= 30, f"visual-{label}: frame samples missing")
            require(notes.get("telegraph_visible") is True, f"visual-{label}: telegraph was not visible during capture")
            require(notes.get("target_lock") is True, f"visual-{label}: manual target lock was not exercised")
            require("03b_target_lock" in [image["name"] for image in images],
                    f"visual-{label}: locked target frame was not captured")
            # Phase 6 adds always-visible quest/skill/auto/NPC controls to the
            # combat HUD. Low quality already drops HUD plate shadows; the
            # low-tier draw guard rises from 100 to 120 to cover those controls
            # (measured 110 calls / 43k primitives) while standard stays 160.
            draw_limit = 120 if label == "low" else 160
            primitive_limit = 120_000 if label == "low" else 200_000
            require(int(notes.get("draw_calls", 9999)) <= draw_limit,
                    f"visual-{label}: {notes.get('draw_calls')} draw calls exceed {draw_limit}")
            require(int(notes.get("primitives", 999999)) <= primitive_limit,
                    f"visual-{label}: {notes.get('primitives')} primitives exceed {primitive_limit}")
            results[label] = {
                "result": "pass", "renderer": result.get("renderer"), "images": images,
                "frame_time": notes.get("frame_time"), "memory": notes.get("memory"),
                "draw_calls": notes.get("draw_calls"), "primitives": notes.get("primitives"),
                "objects": notes.get("objects"), "telegraph_visible": notes.get("telegraph_visible"),
                "target_lock": notes.get("target_lock"),
                "audio_cues": notes.get("audio_history", []),
                "client": run, "server": evidence,
            }
        finally:
            if server.proc is not None and server.proc.returncode is None:
                await server.stop()
    return {"result": "pass", **results}


async def environment_info(args) -> dict:
    try:
        godot_version = await _command_output([args.godot, "--version"])
    except Exception as error:  # noqa: BLE001
        godot_version = f"unavailable: {error}"
    cpu_model = "unknown"
    try:
        for line in Path("/proc/cpuinfo").read_text(encoding="utf-8").splitlines():
            if line.startswith("model name"):
                cpu_model = line.split(":", 1)[1].strip()
                break
    except OSError:
        pass
    return {
        "timestamp_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "godot": godot_version,
        "python": platform.python_version(),
        "platform": platform.platform(),
        "kernel": platform.release(),
        "machine": platform.machine(),
        "cpu_model": cpu_model,
        "cpu_count": os.cpu_count(),
        "display": os.environ.get("DISPLAY", ""),
        "renderer": "gl_compatibility",
        "audio_driver": "Dummy",
        "resolution": "960x540",
        "project": str(Path(args.project).resolve()),
    }


async def _command_output(command: list[str]) -> str:
    proc = await asyncio.create_subprocess_exec(*command, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.STDOUT)
    data, _ = await proc.communicate()
    return data.decode("utf-8", errors="replace").strip()


async def run(args) -> dict:
    output = Path(args.output).resolve()
    output.mkdir(parents=True, exist_ok=True)
    report = {"result": "pass", "environment": await environment_info(args), "scenarios": {}}
    selected = args.modes
    scenario_functions = {
        "hud": scenario_hud,
        "solo": scenario_solo,
        "duo": scenario_duo,
        "target": scenario_target,
        "reconnect": scenario_reconnect,
        "visual": scenario_visual,
    }
    if not args.visual and "visual" in selected:
        selected = [mode for mode in selected if mode != "visual"]
    for mode in selected:
        function = scenario_functions[mode]
        begun = time.monotonic()
        print(f"[combat-check] {mode} ...", flush=True)
        try:
            evidence = await function(args, output)
        except Exception as error:  # noqa: BLE001
            report["result"] = "fail"
            report["scenarios"][mode] = {
                "result": "fail", "error": str(error),
                "seconds": round(time.monotonic() - begun, 2),
            }
            print(f"[combat-check] {mode} FAIL: {error}", flush=True)
            continue
        evidence["seconds"] = round(time.monotonic() - begun, 2)
        report["scenarios"][mode] = evidence
        detail = ""
        if mode == "solo":
            detail = f" first_hit={evidence['notes']['first_effective_attack']['press_to_hit_ms']}ms" \
                     f" respawn={evidence['notes']['respawn']['death_to_respawn_ms']}ms"
        elif mode == "duo":
            detail = f" death_seq={evidence['comparison']['death_seq']}"
        elif mode == "target":
            detail = f" select={evidence['notes']['selection_latency_ms']}ms"
        elif mode == "visual":
            detail = " " + ", ".join(
                f"{label}:p95={evidence[label]['frame_time']['p95_ms']}ms"
                for label in ("standard", "low") if label in evidence and evidence[label]["frame_time"].get("count")
            )
        elif mode == "hud":
            detail = f" cases={len(evidence['cases'])}"
        print(f"[combat-check] {mode} PASS ({evidence['seconds']}s){detail}", flush=True)
    report_path = output / "result.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    if report["result"] != "pass":
        failed = [name for name, data in report["scenarios"].items() if data.get("result") != "pass"]
        raise ScenarioError(f"failed scenarios: {', '.join(failed)}; see {report_path}")
    return report


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--project", required=True)
    parser.add_argument("--server", required=True)
    parser.add_argument("--content", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--modes", default="hud,solo,duo,target,reconnect,visual")
    parser.add_argument("--no-visual", dest="visual", action="store_false")
    parser.add_argument("--visual", dest="visual", action="store_true")
    parser.set_defaults(visual=True)
    args = parser.parse_args()
    args.modes = [item.strip() for item in args.modes.split(",") if item.strip()]
    unknown = [mode for mode in args.modes if mode not in {"hud", "solo", "duo", "target", "reconnect", "visual"}]
    if unknown:
        parser.error(f"unknown modes: {unknown}")
    try:
        report = asyncio.run(run(args))
    except ScenarioError as error:
        print(f"[combat-check] FAIL: {error}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130
    print(f"PASS Phase 3 combat check: {Path(args.output).resolve() / 'result.json'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
