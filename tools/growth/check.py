"""Run the Phase 4 growth slice against the real Go world and Godot client.

Scenarios share one installed client build and freshly launched servers:

* hud       growth HUD/bag layout and input matrix across aspect and notch cases
* solo      kill, loot beam, too_far denial, atomic pickup, bag compare/equip,
            weapon damage difference, discard denials, respawn kill and level-up
* duo       two clients share a kill; ownership denial, owner pickup, drop_gone
* retry     a proxy drops the confirmation of a committed pickup, the client
            reconnects and retries the same request id without duplicating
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


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ScenarioError(message)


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
        raise ScenarioError(f"{log_path.name}: client exited {code}\n{log[-1600:]}")
    if ERROR_RE.search(log):
        raise ScenarioError(f"{log_path.name}: client log contains errors\n{log[-1600:]}")
    return {"exit_code": code, "peak_rss_kib": peak, "log": log_path.name}


def load_result(path: Path, label: str) -> dict:
    require(path.is_file(), f"{label}: missing result file {path}")
    data = json.loads(path.read_text(encoding="utf-8"))
    require(data.get("result") == "pass", f"{label}: result is {data.get('result')}: {data.get('errors')}")
    return data


def validate_solo(result: dict) -> dict:
    notes = result["notes"]
    initial = notes.get("initial", {})
    growth = initial.get("growth", {})
    require(growth.get("level") == 1 and growth.get("attack") == 60 and growth.get("equipped") == "starter",
            "solo: initial growth state unexpected")
    require(initial.get("weapon_asset") == "asset.moss_iron_spear", "solo: starter weapon mesh missing")
    loot = notes.get("loot", {})
    require(loot.get("item") == "item.lost_moonspine" and loot.get("beam_visible") is True,
            "solo: first drop did not reveal the lost_moonspine light pillar")
    require(loot.get("loot_audio") is True and loot.get("banner_seen") is True,
            "solo: loot audiovisual feedback incomplete")
    require(loot.get("kill_to_loot_ms", -1) >= 0, "solo: kill-to-loot timing missing")
    too_far = notes.get("too_far", {})
    require(too_far.get("reason") == "too_far" and too_far.get("drop_kept") is True
            and too_far.get("float_seen") is True, "solo: too_far denial incomplete")
    pickup = notes.get("pickup", {})
    require(pickup.get("item") == "item.lost_moonspine" and pickup.get("drop_removed") is True,
            "solo: pickup did not remove the drop")
    require(pickup.get("bag_size") == 2 and pickup.get("confirmations") == 1,
            "solo: pickup did not add exactly one instance")
    require(pickup.get("pickup_audio") is True and pickup.get("float_seen") is True,
            "solo: pickup feedback incomplete")
    require(pickup.get("tap_to_confirm_ms", 0) > 0, "solo: pickup latency missing")
    bag_equip = notes.get("bag_equip", {})
    require(bag_equip.get("move_blocked") is True, "solo: bag did not block movement")
    require(bag_equip.get("attack_before") == 60 and bag_equip.get("attack_after") == 80,
            "solo: equip did not change attack from 60 to 80")
    require(bag_equip.get("weapon_asset") == "asset.lost_moonspine"
            and bag_equip.get("hud_weapon_name") == "失落月脊",
            "solo: equipped weapon mesh/HUD did not update")
    require(bag_equip.get("equip_audio") is True, "solo: equip cue missing")
    denials = notes.get("denials", {})
    require(denials.get("protected") == "protected" and denials.get("equipped") == "equipped"
            and denials.get("not_owned") == "not_owned",
            "solo: server rejection paths incomplete")
    require(all(denials.get(field) is True for field in
                ("protected_float", "equipped_float", "not_owned_float")),
            "solo: rejection float copy missing")
    kills = notes.get("kills", {})
    require(kills.get("count") == 3, "solo: first encounter was not cleared")
    difference = notes.get("weapon_difference", {})
    require(difference.get("starter_hit") == 60 and difference.get("equipped_hit") == 80,
            "solo: weapon damage difference not observed")
    require(difference.get("attack_level2") == 88, "solo: level-2 attack with rare weapon is not 88")
    levelup = notes.get("levelup", {})
    require(levelup.get("level") == 2 and levelup.get("max_hp") == 140 and levelup.get("hp") == 140,
            "solo: level-up did not grant 140 HP and heal to full")
    require(levelup.get("attack") == 88 and levelup.get("xp_next") == 140,
            "solo: level-up attack/xp curve mismatch")
    require(levelup.get("banner_seen") is True and levelup.get("ring_seen") is True
            and levelup.get("levelup_audio") is True and levelup.get("float_seen") is True,
            "solo: level-up audiovisual feedback incomplete")
    require(notes.get("growth_final", {}).get("level") == 2, "solo: final growth state is not level 2")
    return {
        "initial": initial,
        "loot": loot,
        "too_far": too_far,
        "pickup": pickup,
        "bag_equip": bag_equip,
        "denials": denials,
        "kills": kills,
        "weapon_difference": difference,
        "levelup": levelup,
        "growth_final": notes.get("growth_final"),
        "audio_cues": notes.get("audio_history", []),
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
            run = await run_client(command, directory / f"{name}.log", client_env(output, name), 40)
            log = await read_text(directory / f"{name}.log")
            require(f"PASS combat HUD {size}" in log, f"{name}: missing PASS marker")
            cases.append({"viewport": size, "notch": notch or "none", "result": "pass"})
    return {"result": "pass", "cases": cases}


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
            "--mode=growth", f"--url={url}", f"--result={result_path}",
        ]
        run = await run_client(command, directory / "client.log", client_env(output, "solo"), 120)
        evidence = await server.stop()
        result = load_result(result_path, "solo")
        summary = validate_solo(result)
        return {
            "result": "pass", "notes": summary, "client": run, "server": evidence, "raw": result,
        }
    finally:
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
            "--mode=growth_duo", f"--role={role}", f"--url={url}", f"--dir={directory}",
            f"--result={result_path}",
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
            code = await asyncio.wait_for(proc.wait(), timeout=120)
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
        require(notes["a"].get("drop_id") and notes["a"].get("drop_id") == notes["b"].get("drop_id"),
                "duo: clients disagree on the drop id")
        drop_id = notes["a"].get("drop_id")
        owner = notes["a"].get("drop_owner")
        require(owner in ids.values() and notes["b"].get("drop_owner") == owner,
                "duo: clients disagree on drop ownership")
        killers = [role for role in ("a", "b") if notes[role].get("is_killer") is True]
        require(len(killers) == 1, f"duo: expected exactly one killer, got {killers}")
        owner_role = killers[0]
        other_role = "b" if owner_role == "a" else "a"
        owner_notes = notes[owner_role]
        other_notes = notes[other_role]
        require(owner_notes.get("pickup", {}).get("item") == "item.lost_moonspine",
                "duo: owner did not pick up the rare drop")
        require(owner_notes.get("bag") == ["starter", drop_id], "duo: owner bag mismatch")
        require(other_notes.get("bag") == ["starter"], "duo: non-owner bag was mutated")
        require(other_notes.get("not_owner", {}).get("reason") == "not_owner"
                and other_notes.get("not_owner", {}).get("float_seen") is True
                and other_notes.get("not_owner", {}).get("drop_kept") is True,
                "duo: non-owner did not receive the not_owner denial")
        require(other_notes.get("drop_gone", {}).get("reason") == "drop_gone"
                and other_notes.get("drop_gone", {}).get("float_seen") is True,
                "duo: retry after owner pickup was not denied as drop_gone")
        summary = {
            "player_ids": ids,
            "drop_id": drop_id,
            "drop_owner": owner,
            "killer_role": owner_role,
            "owner_pickup": owner_notes.get("pickup"),
            "non_owner_denials": {
                "not_owner": other_notes.get("not_owner"),
                "drop_gone": other_notes.get("drop_gone"),
            },
            "bags": {role: notes[role].get("bag") for role in ("a", "b")},
            "kill_events": {role: notes[role].get("kill_event_seq") for role in ("a", "b")},
            "audio_cues": {role: notes[role].get("audio_cues", []) for role in ("a", "b")},
        }
        return {
            "result": "pass", "comparison": summary, "clients": runs, "server": evidence,
            "raw": results,
        }
    finally:
        if server.proc is not None and server.proc.returncode is None:
            await server.stop()


class WsInspector:
    """Incrementally scans masked client WebSocket text frames for a pickup action."""

    def __init__(self) -> None:
        self.buffer = bytearray()
        self.handshake_done = False

    def feed(self, data: bytes) -> bool:
        self.buffer.extend(data)
        if not self.handshake_done:
            header_end = self.buffer.find(b"\r\n\r\n")
            if header_end < 0:
                return False
            del self.buffer[:header_end + 4]
            self.handshake_done = True
        found = False
        while True:
            if len(self.buffer) < 2:
                break
            second = self.buffer[1]
            masked = bool(second & 0x80)
            length = second & 0x7F
            pos = 2
            if length == 126:
                if len(self.buffer) < 4:
                    break
                length = int.from_bytes(self.buffer[2:4], "big")
                pos = 4
            elif length == 127:
                if len(self.buffer) < 10:
                    break
                length = int.from_bytes(self.buffer[2:10], "big")
                pos = 10
            mask = b""
            if masked:
                if len(self.buffer) < pos + 4:
                    break
                mask = bytes(self.buffer[pos:pos + 4])
                pos += 4
            if len(self.buffer) < pos + length:
                break
            payload = bytes(self.buffer[pos:pos + length])
            if masked:
                payload = bytes(byte ^ mask[index % 4] for index, byte in enumerate(payload))
            if b'"action":"pickup"' in payload or b'"action": "pickup"' in payload:
                found = True
            del self.buffer[:pos + length]
        return found


class PickupCutProxy:
    """Forwards a pickup action upstream, drops its confirmation, then cuts once.

    The server commits the pickup while the proxy suppresses server-to-client
    frames; the client sees a disconnect with its request still pending and
    retries the same request id after reconnecting.
    """

    def __init__(self, upstream_port: int, hold_seconds: float = 0.45, resume_hold: float = 0.35):
        self.upstream_port = upstream_port
        self.hold_seconds = hold_seconds
        self.resume_hold = resume_hold
        self.server: asyncio.AbstractServer | None = None
        self.port = 0
        self.enabled = True
        self.writers: set = set()
        self.detected = False
        self.cut_done = False
        self.cut_at = 0.0
        self.resumed_at = 0.0
        self.forwarded_at = 0.0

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
            state = {"hold": 0.0, "triggered": False}

            async def client_to_upstream() -> None:
                inspector = WsInspector()
                try:
                    while data := await reader.read(8192):
                        upstream.write(data)
                        await upstream.drain()
                        if not self.cut_done and not state["triggered"] and inspector.feed(data):
                            state["triggered"] = True
                            self.cut_done = True
                            self.detected = True
                            self.forwarded_at = time.monotonic()
                            state["hold"] = time.monotonic() + self.hold_seconds
                            asyncio.create_task(self._cut_once())
                except (OSError, ConnectionError, asyncio.CancelledError):
                    pass

            async def upstream_to_client() -> None:
                try:
                    while data := await upstream_reader.read(8192):
                        if state["hold"] > 0.0:
                            # Suppress the committed pickup confirmation.
                            continue
                        writer.write(data)
                        await writer.drain()
                except (OSError, ConnectionError, asyncio.CancelledError):
                    pass

            tasks = [asyncio.create_task(client_to_upstream()), asyncio.create_task(upstream_to_client())]
            try:
                done, pending = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
                for task in pending:
                    task.cancel()
                await asyncio.gather(*pending, return_exceptions=True)
            finally:
                for task in tasks:
                    if not task.done():
                        task.cancel()
        except (OSError, ConnectionError, asyncio.CancelledError):
            pass
        finally:
            for item in (writer, upstream):
                if item is not None:
                    self.writers.discard(item)
                    try:
                        item.transport.abort()
                    except Exception:  # noqa: BLE001 - best effort teardown
                        pass

    async def _cut_once(self) -> None:
        await asyncio.sleep(self.hold_seconds)
        self.cut_at = time.monotonic()
        self.enabled = False
        for writer in tuple(self.writers):
            try:
                writer.transport.abort()
            except Exception:  # noqa: BLE001
                pass
        await asyncio.sleep(self.resume_hold)
        self.enabled = True
        self.resumed_at = time.monotonic()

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


async def scenario_retry(args, output: Path) -> dict:
    directory = output / "retry"
    directory.mkdir(parents=True, exist_ok=True)
    server = Server(args, directory, "retry")
    await server.start()
    proxy = PickupCutProxy(server.port)
    await proxy.start()
    try:
        result_path = directory / "client.json"
        command = [
            args.godot, "--headless", "--audio-driver", "Dummy", "--max-fps", "60",
            "--path", args.project, "--script", "res://tests/combat_smoke.gd", "--",
            "--mode=growth_retry", f"--url=ws://127.0.0.1:{proxy.port}/world",
            f"--result={result_path}",
        ]
        run = await run_client(command, directory / "client.log", client_env(output, "retry"), 90)
        evidence = await server.stop()
        require(proxy.detected, "retry: proxy never observed a pickup action frame")
        result = load_result(result_path, "retry")
        retry = result["notes"].get("retry", {})
        require(retry.get("pending_while_offline") is True and retry.get("request_kept_across_cut") is True,
                "retry: pending pickup was not preserved across the disconnect")
        require(retry.get("generation_after", 0) > retry.get("generation_before", 0),
                "retry: client did not reconnect with a new generation")
        require(retry.get("confirmation_request") == retry.get("request_id")
                and retry.get("request_id"), "retry: confirmation did not match the original request id")
        require(retry.get("bag") == ["starter", retry.get("drop_id")] and retry.get("drop_count") == 1,
                "retry: item was duplicated or lost")
        require(retry.get("duplicate_confirmation") is True, "retry: duplicate confirmation feedback missing")
        require(retry.get("pickup_cue_absent") is True and retry.get("tap_cue") is True,
                "retry: duplicate confirmation replayed the pickup cue")
        require(retry.get("pickup_pending_after") is False, "retry: pending flag stayed set")
        require(retry.get("confirmations_after_resume") == 1,
                "retry: expected one confirmation after resume")
        proxy_evidence = {
            "detected": proxy.detected,
            "hold_seconds": proxy.hold_seconds,
            "resume_hold_seconds": proxy.resume_hold,
            "forward_to_cut_ms": round((proxy.cut_at - proxy.forwarded_at) * 1000),
            "cut_to_resume_ms": round((proxy.resumed_at - proxy.cut_at) * 1000),
        }
        return {
            "result": "pass", "retry": retry, "proxy": proxy_evidence,
            "client": run, "server": evidence, "raw": result,
        }
    finally:
        await proxy.close()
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
    for label, extra in (("standard", []), ("low", ["--quality=low"])):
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
                "--mode=growth_visual", f"--quality={quality}",
                f"--url=ws://127.0.0.1:{server.port}/world",
                f"--shots-dir={shots}", f"--result={result_path}", *extra,
            ]
            run = await run_client(command, directory / "client.log",
                                   client_env(output, f"visual-{label}"), 150)
            evidence = await server.stop()
            result = load_result(result_path, f"visual-{label}")
            notes = result["notes"]
            images = []
            for name in notes.get("shots", []):
                path = shots / f"{name}.png"
                require(path.is_file() and path.stat().st_size > 4096, f"visual-{label}: missing image {name}")
                width, height = png_size(path)
                require((width, height) == (960, 540),
                        f"visual-{label}: {name} is {width}x{height}, expected 960x540")
                images.append({"name": name, "bytes": path.stat().st_size, "size": [width, height]})
            names = [image["name"] for image in images]
            for required in ("01_loot_beam", "02_bag_compare", "03_equipped_world", "04_level_up"):
                require(required in names, f"visual-{label}: missing shot {required}")
            require(notes.get("beam_visible") is True, f"visual-{label}: loot light pillar was not visible")
            require(notes.get("bag_open") is True, f"visual-{label}: bag panel was not open for capture")
            require(notes.get("ring_seen") is True and notes.get("banner_seen") is True,
                    f"visual-{label}: level-up effects were not visible")
            require(notes.get("growth_final", {}).get("level") == 2,
                    f"visual-{label}: growth flow did not reach level 2")
            require(notes.get("frame_time", {}).get("count", 0) >= 30,
                    f"visual-{label}: frame samples missing")
            # The 2026-12 inventory panel (36-cell grid, filters, tabs, compare
            # card, badges and preview) raised the 2D panel command count; the
            # budgets below were re-measured under llvmpipe (standard 264, low 211).
            draw_limit = 225 if label == "low" else 280
            primitive_limit = 120_000 if label == "low" else 200_000
            peak_draw_calls = int(notes.get("peak_draw_calls", 9999))
            peak_primitives = int(notes.get("peak_primitives", 999999))
            require(peak_draw_calls <= draw_limit,
                    f"visual-{label}: peak {peak_draw_calls} draw calls exceed {draw_limit}")
            require(peak_primitives <= primitive_limit,
                    f"visual-{label}: peak {peak_primitives} primitives exceed {primitive_limit}")
            results[label] = {
                "result": "pass", "renderer": result.get("renderer"), "images": images,
                "frame_time": notes.get("frame_time"), "memory": notes.get("memory"),
                "draw_calls": notes.get("draw_calls"), "primitives": notes.get("primitives"),
                "objects": notes.get("objects"), "peak_draw_calls": peak_draw_calls,
                "peak_primitives": peak_primitives, "peak_objects": notes.get("peak_objects"),
                "beam_visible": notes.get("beam_visible"), "bag_open": notes.get("bag_open"),
                "ring_seen": notes.get("ring_seen"), "banner_seen": notes.get("banner_seen"),
                "growth_final": notes.get("growth_final"),
                "audio_cues": notes.get("audio_history", []),
                "client": run, "server": evidence,
            }
        finally:
            if server.proc is not None and server.proc.returncode is None:
                await server.stop()
    return {"result": "pass", **results}


async def environment_info(args) -> dict:
    try:
        proc = await asyncio.create_subprocess_exec(
            args.godot, "--version", stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.STDOUT)
        data, _ = await proc.communicate()
        godot_version = data.decode("utf-8", errors="replace").strip()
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


async def run(args) -> dict:
    output = Path(args.output).resolve()
    output.mkdir(parents=True, exist_ok=True)
    report = {"result": "pass", "environment": await environment_info(args), "scenarios": {}}
    selected = args.modes
    scenario_functions = {
        "hud": scenario_hud,
        "solo": scenario_solo,
        "duo": scenario_duo,
        "retry": scenario_retry,
        "visual": scenario_visual,
    }
    if not args.visual and "visual" in selected:
        selected = [mode for mode in selected if mode != "visual"]
    for mode in selected:
        function = scenario_functions[mode]
        begun = time.monotonic()
        print(f"[growth-check] {mode} ...", flush=True)
        try:
            evidence = await function(args, output)
        except Exception as error:  # noqa: BLE001
            report["result"] = "fail"
            report["scenarios"][mode] = {
                "result": "fail", "error": str(error),
                "seconds": round(time.monotonic() - begun, 2),
            }
            print(f"[growth-check] {mode} FAIL: {error}", flush=True)
            continue
        evidence["seconds"] = round(time.monotonic() - begun, 2)
        report["scenarios"][mode] = evidence
        detail = ""
        if mode == "solo":
            notes = evidence["notes"]
            detail = (f" pickup={notes['pickup']['tap_to_confirm_ms']}ms"
                      f" hit={notes['weapon_difference']['starter_hit']}->{notes['weapon_difference']['equipped_hit']}"
                      f" level={notes['levelup']['level']}")
        elif mode == "duo":
            detail = f" drop={evidence['comparison']['drop_id']} owner={evidence['comparison']['drop_owner']}"
        elif mode == "retry":
            retry = evidence["retry"]
            detail = f" req={retry['request_id'][:8]} cut={evidence['proxy']['forward_to_cut_ms']}ms"
        elif mode == "visual":
            detail = " " + ", ".join(
                f"{label}:peak_draw={evidence[label]['peak_draw_calls']}"
                f"/p95={evidence[label]['frame_time']['p95_ms']}ms"
                for label in ("standard", "low") if label in evidence and evidence[label]["frame_time"].get("count")
            )
        elif mode == "hud":
            detail = f" cases={len(evidence['cases'])}"
        print(f"[growth-check] {mode} PASS ({evidence['seconds']}s){detail}", flush=True)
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
    parser.add_argument("--modes", default="hud,solo,duo,retry,visual")
    parser.add_argument("--no-visual", dest="visual", action="store_false")
    parser.add_argument("--visual", dest="visual", action="store_true")
    parser.set_defaults(visual=True)
    args = parser.parse_args()
    args.modes = [item.strip() for item in args.modes.split(",") if item.strip()]
    unknown = [mode for mode in args.modes if mode not in {"hud", "solo", "duo", "retry", "visual"}]
    if unknown:
        parser.error(f"unknown modes: {unknown}")
    try:
        asyncio.run(run(args))
    except ScenarioError as error:
        print(f"[growth-check] FAIL: {error}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130
    print(f"PASS Phase 4 growth check: {Path(args.output).resolve() / 'result.json'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
