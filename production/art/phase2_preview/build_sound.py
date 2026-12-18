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


def _render_loop(name, duration, synth):
    rng = random.Random(name)
    samples = synth(int(RATE * duration), rng)
    return _normalize(samples, peak=0.6)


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


def _circular_average(values, window, passes):
    # Circular moving averages keep every sample connected across the loop seam.
    count = len(values)
    smoothed = list(values)
    for _ in range(passes):
        total = sum(smoothed[i % count] for i in range(window))
        current = [0.0] * count
        for i in range(count):
            current[i] = total / window
            total += smoothed[(i + window) % count] - smoothed[i]
        smoothed = current
    return smoothed


def _scale_rms(values, target):
    rms = math.sqrt(sum(value * value for value in values) / max(len(values), 1))
    if rms <= 1e-9:
        return [0.0] * len(values)
    scale = target / rms
    return [value * scale for value in values]


def _gate_loop(count, rng):
    # Wind through the old moon gate with sparse ember crackle. Noise beds are
    # smoothed circularly and gusts use whole cycles over the loop duration, so
    # the last sample flows into the first without a seam.
    low = _circular_average([rng.uniform(-1.0, 1.0) for _ in range(count)], 181, 3)
    air = _circular_average([rng.uniform(-1.0, 1.0) for _ in range(count)], 9, 2)
    low = _scale_rms(low, 0.72)
    air = _scale_rms(air, 0.22)
    duration = count / RATE
    samples = [0.0] * count
    for i in range(count):
        t = i / RATE
        gust = (0.62 + 0.24 * math.sin(TAU * 3.0 * t / duration + 0.7)
                + 0.12 * math.sin(TAU * 5.0 * t / duration + 2.1))
        drift = (0.55 + 0.28 * math.sin(TAU * 4.0 * t / duration + 1.3)
                 + 0.17 * math.sin(TAU * 7.0 * t / duration + 0.2))
        samples[i] = low[i] * gust + air[i] * drift
    for _ in range(9):
        start = rng.randrange(count)
        length = int(RATE * rng.uniform(0.015, 0.04))
        tau = rng.uniform(0.003, 0.009)
        amplitude = rng.uniform(0.18, 0.42) * rng.choice((-1.0, 1.0))
        for step in range(length):
            samples[(start + step) % count] += (
                amplitude * rng.uniform(-1.0, 1.0) * math.exp(-step / (tau * RATE)))
    return [math.tanh(value * 1.1) for value in samples]


def _add_ring(samples, start, frequency, amplitude, decay, seconds, partials):
    count = len(samples)
    steps = min(count, int(RATE * seconds))
    decay_step = math.exp(-1.0 / (decay * RATE))
    attack = max(1, int(RATE * 0.004))
    for ratio, weight in partials:
        phase_step = TAU * frequency * ratio / RATE
        gain = amplitude * weight
        for step in range(steps):
            if gain < 1e-4:
                break
            envelope = gain * min(1.0, step / attack)
            samples[(start + step) % count] += math.sin(phase_step * step) * envelope
            gain *= decay_step


def _add_drum(samples, start, amplitude, rng):
    count = len(samples)
    steps = int(RATE * 0.32)
    attack = max(1, int(RATE * 0.002))
    snap_steps = int(RATE * 0.02)
    phase = 0.0
    for step in range(steps):
        t = step / RATE
        phase += TAU * (48.0 + 30.0 * math.exp(-t / 0.04)) / RATE
        tone = math.sin(phase) * math.exp(-t / 0.11)
        snap = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.006) * 0.25 if step < snap_steps else 0.0
        samples[(start + step) % count] += amplitude * min(1.0, step / attack) * (tone + snap)


def _nightfall_music(count, rng):
    # Dark D-minor drone with a repeating low bell and frame-drum motif. Every
    # partial uses a whole number of cycles over the loop and decaying tails
    # wrap modulo the loop length, keeping the seam continuous.
    duration = count / RATE
    unit = 1.0 / duration

    def snap(frequency):
        return round(frequency * duration) * unit

    base = snap(73.416)
    voices = [
        (base, 0.32, 1, 0.3, 0.32),
        (base + unit, 0.18, 2, 1.4, 0.40),
        (snap(110.0), 0.22, 1, 2.2, 0.30),
        (snap(146.83), 0.15, 3, 0.5, 0.42),
        (snap(174.61), 0.09, 2, 2.9, 0.50),
        (snap(220.0), 0.06, 4, 1.1, 0.55),
    ]
    samples = [0.0] * count
    for i in range(count):
        t = i / RATE
        value = 0.0
        for frequency, amplitude, cycles, phase, depth in voices:
            swell = 1.0 - depth * (0.5 + 0.5 * math.sin(TAU * cycles * t / duration + phase))
            value += amplitude * swell * math.sin(TAU * frequency * t + phase)
        samples[i] = value
    bell = ((1.0, 1.0), (2.0, 0.32), (2.76, 0.15), (4.07, 0.06))
    for offset in (0.55, 4.55):
        _add_ring(samples, int(RATE * offset), 293.66, 0.13, 0.60, 2.4, bell)
    for offset in (2.55, 6.55):
        _add_ring(samples, int(RATE * offset), 220.0, 0.10, 0.72, 2.6,
                  ((1.0, 1.0), (2.0, 0.28), (3.0, 0.12)))
    for index, offset in enumerate((0.0, 2.0, 4.0, 6.0)):
        _add_drum(samples, int(RATE * offset), 0.14 if index % 2 == 0 else 0.10, rng)
    return [math.tanh(value * 1.12) for value in samples]


LOOP_KINDS = {"ambience", "music"}

CLIPS = {
    "ambience": {
        "gate": (4.0, _gate_loop),
    },
    "music": {
        "nightfall": (8.0, _nightfall_music),
    },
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
    if kind in LOOP_KINDS:
        samples = _render_loop(clip, duration, synth)
    else:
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
