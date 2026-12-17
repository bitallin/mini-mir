"""Synthesize the original procedural Nightfall trial sound effects."""

import argparse
import io
import math
import random
import struct
import wave
from pathlib import Path

RATE = 22050
TAU = 2.0 * math.pi


def _clip_sample(value):
    return math.tanh(value * 1.15)


def _normalize(samples, peak=0.75):
    largest = max((abs(value) for value in samples), default=1.0)
    if largest <= 1e-9:
        largest = 1.0
    scale = peak / largest
    return [int(max(-1.0, min(1.0, value * scale)) * 32767) for value in samples]


def _envelope(t, duration, attack, release):
    if t < attack:
        return t / max(attack, 1e-6)
    if t > duration - release:
        return max(0.0, (duration - t) / max(release, 1e-6))
    return 1.0


def _render(name, duration, synth):
    rng = random.Random(name)
    count = int(RATE * duration)
    samples = []
    for index in range(count):
        t = index / RATE
        samples.append(_clip_sample(synth(t, duration, rng)))
    return _normalize(samples)


def _swing(t, duration, rng):
    air = rng.uniform(-1.0, 1.0)
    envelope = math.sin(math.pi * min(1.0, t / duration)) ** 1.4
    sweep = math.sin(TAU * (210.0 * t + 620.0 * t * t / duration))
    return envelope * (air * 0.55 + sweep * 0.35)


def _hit(t, duration, rng):
    noise = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.022)
    body = math.sin(TAU * 205.0 * t) * math.exp(-t / 0.055)
    ring = math.sin(TAU * 610.0 * t) * math.exp(-t / 0.028)
    click = 1.0 if t < 0.006 else 0.0
    return noise * 0.7 + body * 0.8 + ring * 0.3 + click * 0.25


def _fire(t, duration, rng):
    noise = rng.uniform(-1.0, 1.0)
    envelope = _envelope(t, duration, 0.025, 0.30)
    sweep = math.sin(TAU * (145.0 * t - 105.0 * t * t / duration))
    crackle = (1.0 if rng.random() < 0.035 else 0.0) * rng.uniform(0.3, 1.0)
    return envelope * (noise * 0.45 + sweep * 0.5 + crackle * 0.55)


def _warning(t, duration, rng):
    envelope = _envelope(t, duration, 0.04, 0.14)
    pulse = 0.55 + 0.45 * math.sin(TAU * 5.5 * t)
    low = math.sin(TAU * (108.0 + 24.0 * t) * t)
    overtone = math.sin(TAU * 216.0 * t) * 0.3
    return envelope * pulse * (low * 0.75 + overtone)


def _slam(t, duration, rng):
    envelope = _envelope(t, duration, 0.004, 0.28)
    sweep_phase = 62.0 * t + 58.0 * (1.0 - math.exp(-t / 0.16)) * 0.9
    low = math.sin(TAU * sweep_phase) * math.exp(-t / 0.17)
    thump = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.045)
    return envelope * (low * 0.95 + thump * 0.45)


def _hurt(t, duration, rng):
    phase = 1.0 - math.exp(-t / 0.11)
    tone = math.sin(TAU * (170.0 - 75.0 * phase) * t) * math.exp(-t / 0.075)
    scrape = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.025)
    return _envelope(t, duration, 0.003, 0.05) * (tone * 0.85 + scrape * 0.35)


def _heal(t, duration, rng):
    envelope = _envelope(t, duration, 0.03, 0.16)
    shimmer = 0.0
    for offset, frequency in ((0.0, 392.0), (0.055, 523.25), (0.11, 659.25)):
        local = t - offset
        if local >= 0:
            shimmer += math.sin(TAU * frequency * local) * math.exp(-local / 0.16)
    return envelope * shimmer * 0.55


def _levelup(t, duration, rng):
    total = 0.0
    for index, frequency in enumerate((392.0, 493.88, 587.33, 783.99)):
        local = t - index * 0.085
        if local >= 0:
            envelope = _envelope(local, 0.30, 0.012, 0.22)
            total += envelope * (math.sin(TAU * frequency * local)
                                 + 0.25 * math.sin(TAU * frequency * 2.0 * local))
    return total * 0.55


def _loot(t, duration, rng):
    total = 0.0
    for offset, frequency, level in ((0.0, 523.25, 1.0), (0.09, 783.99, 0.85), (0.18, 1046.5, 0.65)):
        local = t - offset
        if local >= 0:
            total += math.sin(TAU * frequency * local) * math.exp(-local / 0.24) * level
    shimmer = math.sin(TAU * 1568.0 * t) * math.exp(-t / 0.10) * 0.18
    return _envelope(t, duration, 0.01, 0.25) * (total * 0.55 + shimmer)


def _pickup(t, duration, rng):
    frequency = 660.0 if t < 0.085 else 880.0
    local = t if t < 0.085 else t - 0.085
    envelope = _envelope(t, duration, 0.006, 0.10)
    return envelope * math.sin(TAU * frequency * local) * math.exp(-local / 0.09) * 0.8


def _clear(t, duration, rng):
    total = 0.0
    for index, frequency in enumerate((261.63, 329.63, 392.0, 523.25)):
        local = t - index * 0.07
        if local >= 0:
            total += math.sin(TAU * frequency * local) * math.exp(-local / 0.30)
    bass = math.sin(TAU * 130.81 * t) * math.exp(-t / 0.28) * 0.55
    return _envelope(t, duration, 0.02, 0.28) * (total * 0.42 + bass)


def _dodge(t, duration, rng):
    air = rng.uniform(-1.0, 1.0)
    envelope = math.sin(math.pi * min(1.0, t / duration)) ** 1.5
    sweep = math.sin(TAU * (380.0 * t - 720.0 * t * t / duration))
    return envelope * (air * 0.72 + sweep * 0.24)


def _low_life(t, duration, rng):
    total = 0.0
    for offset, level in ((0.0, 1.0), (0.16, 0.72)):
        local = t - offset
        if local >= 0:
            envelope = _envelope(local, 0.17, 0.008, 0.10)
            thump = math.sin(TAU * (72.0 - 30.0 * local) * local) * math.exp(-local / 0.055)
            total += envelope * thump * level
    return total * 0.9


def _death(t, duration, rng):
    envelope = _envelope(t, duration, 0.01, 0.42)
    fall = math.sin(TAU * (110.0 - 56.0 * (t / duration)) * t) * math.exp(-t / 0.30)
    sub = math.sin(TAU * 55.0 * t) * math.exp(-t / 0.36) * 0.65
    thud = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.05) * 0.35
    return envelope * (fall * 0.8 + sub + thud)


def _ui_tap(t, duration, rng):
    body = math.sin(TAU * 520.0 * t) * math.exp(-t / 0.012)
    knock = math.sin(TAU * 1320.0 * t) * math.exp(-t / 0.006) * 0.5
    grain = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.003) * 0.35
    return _envelope(t, duration, 0.001, 0.025) * (body * 0.8 + knock + grain)


def _ui_cancel(t, duration, rng):
    phase = t / duration
    bone = math.sin(TAU * (780.0 - 360.0 * phase) * t) * math.exp(-t / 0.008)
    click = math.sin(TAU * 1650.0 * t) * math.exp(-t / 0.004) * 0.45
    return _envelope(t, duration, 0.001, 0.014) * (bone * 0.8 + click)


def _deny(t, duration, rng):
    total = 0.0
    for offset, level in ((0.0, 1.0), (0.075, 0.7)):
        local = t - offset
        if local >= 0:
            envelope = _envelope(local, 0.09, 0.002, 0.06)
            tone = math.sin(TAU * (196.0 - 40.0 * local) * local) * math.exp(-local / 0.035)
            click = math.sin(TAU * 740.0 * local) * math.exp(-local / 0.006) * 0.25
            total += envelope * (tone * 0.8 + click) * level
    return total * 0.75


def _ui_ready(t, duration, rng):
    envelope = _envelope(t, duration, 0.008, 0.10)
    first = math.sin(TAU * 783.99 * t) * math.exp(-t / 0.055)
    second = 0.0
    if t >= 0.045:
        local = t - 0.045
        second = math.sin(TAU * 1174.66 * local) * math.exp(-local / 0.055) * 0.75
    return envelope * (first * 0.7 + second)


CLIPS = {
    "sfx": {
        "swing": (0.16, _swing),
        "dodge": (0.22, _dodge),
        "deny": (0.18, _deny),
        "hit": (0.14, _hit),
        "fire": (0.42, _fire),
        "warning": (0.42, _warning),
        "slam": (0.48, _slam),
        "hurt": (0.18, _hurt),
        "low_life": (0.42, _low_life),
        "death": (0.68, _death),
        "heal": (0.32, _heal),
        "levelup": (0.55, _levelup),
        "loot": (0.62, _loot),
        "pickup": (0.22, _pickup),
        "clear": (0.65, _clear),
    },
    "ui": {
        "tap": (0.06, _ui_tap),
        "cancel": (0.04, _ui_cancel),
        "ready": (0.14, _ui_ready),
    },
}


def render(kind, clip):
    duration, synth = CLIPS[kind][clip]
    samples = _render(clip, duration, synth)
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as stream:
        stream.setnchannels(1)
        stream.setsampwidth(2)
        stream.setframerate(RATE)
        stream.writeframes(struct.pack(f"<{len(samples)}h", *samples))
    return buffer.getvalue()


def filename(kind, clip):
    return f"{kind}_{clip}.wav"


def build(output):
    output = Path(output)
    output.mkdir(parents=True, exist_ok=True)
    paths = []
    for kind in sorted(CLIPS):
        for clip in sorted(CLIPS[kind]):
            path = output / filename(kind, clip)
            path.write_bytes(render(kind, clip))
            paths.append(path)
    return paths


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, default=Path(__file__).resolve().parent / "godot")
    args = parser.parse_args()
    for path in build(args.output):
        print(f"{path.name}: {path.stat().st_size} bytes")


if __name__ == "__main__":
    main()
