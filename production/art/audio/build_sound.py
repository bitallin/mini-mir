"""Synthesize the original procedural Nightfall sound effects."""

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


def _relic(t, duration, rng):
    # A low metal impact, resonating crystal and scattered fragments.
    # Inharmonic partials leave space for the warning cue and speech.
    strike = math.sin(TAU * (168 - 185 * t) * t) * math.exp(-18 * t)
    crack = rng.uniform(-1, 1) * math.exp(-66 * t)
    glass = sum(gain * math.sin(TAU * hz * t) * math.exp(-decay * t)
                for hz, gain, decay in ((747, .31, 4), (1159, .25, 3.7), (1881, .15, 5), (3437, .09, 7)))
    flecks = 0.0
    for delay, hz in ((.054, 2647), (.108, 1981), (.177, 3281), (.307, 2399)):
        age = t - delay
        if age > 0:
            flecks += math.sin(TAU * hz * age) * math.exp(-19 * age) * min(1, age * 800)
    return _envelope(t, duration, .002, .18) * (.63 * strike + .35 * crack + glass + .22 * flecks)


def _boss_intro(t, duration, rng):
    # A distant iron bell, followed by a rising funerary fifth and a breath of
    # cold air. The long release sits under the title banner without masking
    # the first authoritative windup cue.
    bell = sum(gain * math.sin(TAU * hz * t) * math.exp(-decay * t)
               for hz, gain, decay in ((73.4, .54, 1.7), (110.0, .28, 2.2),
                                       (146.8, .22, 2.8), (220.0, .10, 4.3)))
    answer = 0.0
    for delay, hz, level in ((.20, 293.7, .24), (.28, 440.0, .16)):
        age = t - delay
        if age > 0:
            answer += math.sin(TAU * hz * age) * math.exp(-2.4 * age) * level
    sweep = math.sin(TAU * (146.8 + 28.0 * t) * t) * math.exp(-2.1 * t) * .18
    air = rng.uniform(-1, 1) * math.sin(math.pi * min(1, t / duration)) ** 2 * .22
    return _envelope(t, duration, .025, .32) * (bell + answer + sweep + air)


def _boss_enrage(t, duration, rng):
    # Phase-two rupture: sub impact, swelling dissonant pulse and one sharp
    # stone crack at the visual beat near 0.55 s.
    progress = t / duration
    sub = math.sin(TAU * (62.0 - 24.0 * progress) * t) * math.exp(-2.0 * t)
    growl = (math.sin(TAU * 96.0 * t + 2.8 * math.sin(TAU * 13.0 * t))
             * (.54 + .46 * math.sin(TAU * 13.0 * t)) * math.exp(-.85 * t))
    rise = math.sin(TAU * (146.0 + 112.0 * progress + 68.0 * progress * progress) * t)
    rise *= math.sin(math.pi * min(1.0, progress * 1.12)) ** .7 * .28
    crack_window = math.exp(-((t - .55) / .028) ** 2)
    crack = rng.uniform(-1, 1) * crack_window * .52
    return _envelope(t, duration, .006, .20) * (sub * .82 + growl * .50 + rise + crack)


def _boss_death(t, duration, rng):
    # The signature collapses from a falling minor drone into a long shatter
    # and a fading high resonance, matching the 2.4 s dissolve ritual.
    progress = t / duration
    collapse = math.sin(TAU * (132.0 - 88.0 * progress) * t) * math.exp(-1.35 * t)
    hollow = math.sin(TAU * (66.0 - 20.0 * progress) * t) * math.exp(-.72 * t) * .52
    shatter = rng.uniform(-1, 1) * math.exp(-2.8 * max(0.0, t - .04)) * .34
    fragments = 0.0
    for delay, hz, decay in ((.12, 1046.5, 3.0), (.27, 784.0, 2.5),
                             (.49, 1318.5, 3.7), (.82, 1975.5, 4.8)):
        age = t - delay
        if age > 0:
            fragments += math.sin(TAU * hz * age) * math.exp(-decay * age) * .13
    tail = math.sin(TAU * 110.0 * t) * math.exp(-.92 * t) * .22
    return _envelope(t, duration, .012, .58) * (collapse * .68 + hollow + shatter + fragments + tail)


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


def _ui_use(t, duration, rng):
    # Potion gulp: two soft liquid bubbles and a faint cork fizz.
    total = 0.0
    for offset, frequency, level in ((0.0, 320.0, 1.0), (0.11, 400.0, 0.8), (0.20, 510.0, 0.6)):
        local = t - offset
        if local >= 0:
            envelope = _envelope(local, 0.11, 0.01, 0.07)
            tone = math.sin(TAU * (frequency + 120.0 * local) * local) * math.exp(-local / 0.045)
            total += envelope * tone * level
    fizz = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.03) * 0.18
    return total * 0.7 + fizz


def _ui_lock(t, duration, rng):
    # Iron latch: sharp click followed by a short low bolt thud.
    click = math.sin(TAU * 1480.0 * t) * math.exp(-t / 0.007)
    latch = math.sin(TAU * (420.0 - 160.0 * t) * t) * math.exp(-t / 0.035)
    grain = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.004) * 0.3
    return _envelope(t, duration, 0.001, 0.05) * (click * 0.55 + latch * 0.8 + grain)


def _ui_split(t, duration, rng):
    # Two quick bone ticks: separate one stack from another.
    total = 0.0
    for offset, frequency, level in ((0.0, 920.0, 1.0), (0.075, 1160.0, 0.8)):
        local = t - offset
        if local >= 0:
            envelope = _envelope(local, 0.06, 0.001, 0.045)
            total += envelope * math.sin(TAU * frequency * local) * math.exp(-local / 0.018) * level
    return total * 0.8


def _ui_salvage(t, duration, rng):
    # Forge hammer strike on scrap with a metallic ring and coin shimmer.
    noise = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.018)
    thud = math.sin(TAU * (150.0 - 60.0 * t) * t) * math.exp(-t / 0.07)
    ring = math.sin(TAU * 720.0 * t) * math.exp(-t / 0.09) * 0.4
    ring2 = math.sin(TAU * 1080.0 * t) * math.exp(-t / 0.06) * 0.24
    sparkle = 0.0
    local = t - 0.09
    if local >= 0:
        sparkle = math.sin(TAU * 1568.0 * local) * math.exp(-local / 0.08) * 0.35
    return _envelope(t, duration, 0.002, 0.12) * (noise * 0.4 + thud * 0.85 + ring + ring2 + sparkle)


def _ui_enhance(t, duration, rng):
    # Rising forge chime after a hammer tap: anvil tap + ascending partials.
    tap = math.sin(TAU * 880.0 * t) * math.exp(-t / 0.02) * 0.5
    total = tap
    for index, frequency in enumerate((392.0, 523.25, 659.25, 880.0)):
        offset = 0.045 + index * 0.04
        local = t - offset
        if local >= 0:
            total += math.sin(TAU * frequency * local) * math.exp(-local / 0.11) * 0.42
    warmth = math.sin(TAU * 196.0 * t) * math.exp(-t / 0.12) * 0.3
    return _envelope(t, duration, 0.004, 0.12) * (total + warmth)


def _skill_warrior(t, duration, rng):
    # Flame wheel: sweeping air, brass ring and sparse ember crackle.
    sweep = math.sin(TAU * (320.0 * t + 140.0 * t * t / duration)) * math.exp(-t / 0.18)
    ring = (math.sin(TAU * 174.0 * t) + 0.55 * math.sin(TAU * 261.0 * t)
            + 0.3 * math.sin(TAU * 523.0 * t)) * math.exp(-t / 0.22)
    whoosh = rng.uniform(-1.0, 1.0) * math.sin(math.pi * min(1.0, t / 0.24)) * 0.6
    crackle = (1.0 if rng.random() < 0.04 else 0.0) * rng.uniform(-1.0, 1.0) * 0.32
    return _envelope(t, duration, 0.015, 0.30) * (ring * 0.48 + sweep * 0.34 + whoosh + crackle)


def _skill_mage(t, duration, rng):
    # Frost star: brittle crystal cluster with a short freeze snap.
    total = 0.0
    for offset, frequency, level in ((0.0, 987.77, 1.0), (0.045, 1318.51, 0.8),
                                     (0.09, 1567.98, 0.65), (0.14, 1975.53, 0.5)):
        local = t - offset
        if local >= 0:
            total += math.sin(TAU * frequency * local) * math.exp(-local / 0.16) * level
    snap = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.012) * 0.55
    shard = (1.0 if rng.random() < 0.045 else 0.0) * rng.uniform(-1.0, 1.0) * 0.25
    return _envelope(t, duration, 0.012, 0.26) * (total * 0.42 + snap + shard * math.exp(-t / 0.14))


def _skill_taoist(t, duration, rng):
    # Rejuvenation circle: warm rising third/fifth bells over a low drone.
    total = 0.0
    for offset, frequency, level in ((0.0, 392.0, 0.8), (0.07, 587.33, 0.85),
                                     (0.14, 783.99, 0.75), (0.21, 987.77, 0.5)):
        local = t - offset
        if local >= 0:
            total += math.sin(TAU * frequency * local) * math.exp(-local / 0.26) * level
    warm = math.sin(TAU * 196.0 * t) * math.exp(-t / 0.30) * 0.35
    breath = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.04) * 0.12
    return _envelope(t, duration, 0.03, 0.28) * (total * 0.44 + warm + breath)


def _boss_meteor(t, duration, rng):
    # Falling star warning: descending whistle over a low pulse bed.
    phase = 880.0 * t - 520.0 * t * t / (2.0 * duration)
    whistle = math.sin(TAU * phase) * 0.42
    rumble = math.sin(TAU * 54.0 * t) * math.exp(-t / 0.20)
    air = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.12) * 0.3
    pulse = 0.55 + 0.45 * math.sin(TAU * 7.0 * t)
    return _envelope(t, duration, 0.015, 0.16) * pulse * (whistle + rumble * 0.75 + air)


def _boss_ring(t, duration, rng):
    # Fire ring warning: two low expanding beats with a rising inner-ring tone.
    total = 0.0
    for offset, level in ((0.0, 1.0), (0.16, 0.72)):
        local = t - offset
        if local >= 0:
            total += math.sin(TAU * (64.0 - 14.0 * local) * local) * math.exp(-local / 0.08) * level
    rise = math.sin(TAU * (220.0 * t + 360.0 * t * t / duration)) * math.exp(-t / 0.26) * 0.3
    air = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.09) * 0.22
    return _envelope(t, duration, 0.008, 0.22) * (total * 0.7 + rise + air)


def _warrior_slaughter(t, duration, rng):
    # 攻杀剑术: tight metallic double-slash accent.
    air = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.028)
    ring = (math.sin(TAU * 1320.0 * t) + 0.6 * math.sin(TAU * 1980.0 * t)) * math.exp(-t / 0.055)
    sweep = math.sin(TAU * (420.0 * t + 900.0 * t * t / duration)) * math.exp(-t / 0.05) * 0.45
    second = 0.0
    if t >= 0.06:
        local = t - 0.06
        second = (math.sin(TAU * 1760.0 * local) * math.exp(-local / 0.045)
                  + rng.uniform(-1.0, 1.0) * math.exp(-local / 0.02) * 0.5) * 0.7
    return _envelope(t, duration, 0.002, 0.12) * (air * 0.55 + ring * 0.55 + sweep + second)


def _warrior_trance(t, duration, rng):
    # 战意: rising war-horn swell over a chest thump.
    rise = 96.0 + 68.0 * min(1.0, t / (duration * 0.75))
    phase = TAU * (96.0 * t + 68.0 * t * t / (duration * 1.5))
    horn = (math.sin(phase) + 0.45 * math.sin(2.0 * phase) + 0.22 * math.sin(3.0 * phase))
    breath = rng.uniform(-1.0, 1.0) * 0.18
    thump = math.sin(TAU * 58.0 * t) * math.exp(-t / 0.10) * 0.9
    return _envelope(t, duration, 0.03, 0.24) * (horn * 0.46 + breath * (0.4 + 0.06 * rise) + thump)


def _warrior_half_moon(t, duration, rng):
    # 半月弯刀: broad two-layered whoosh for a 230-degree sweep.
    air = rng.uniform(-1.0, 1.0)
    air2 = sum(rng.uniform(-1.0, 1.0) for _ in range(3)) / 3.0
    swell = math.sin(math.pi * min(1.0, t / duration)) ** 1.2
    sweep = math.sin(TAU * (240.0 * t + 260.0 * t * t / duration))
    shimmer = math.sin(TAU * (960.0 * t - 420.0 * t * t / duration)) * 0.25
    return swell * (air * 0.32 + air2 * 0.5 + sweep * 0.42 + shimmer)


def _warrior_pierce(t, duration, rng):
    # 刺杀剑术: needle-sharp thrust with a fast rising zing.
    phase = TAU * (520.0 * t + 2600.0 * t * t / (2.0 * duration))
    zing = math.sin(phase) * math.exp(-t / 0.055)
    rip = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.02) * 0.7
    low = math.sin(TAU * 150.0 * t) * math.exp(-t / 0.05) * 0.5
    return _envelope(t, duration, 0.002, 0.13) * (zing * 0.72 + rip + low)


def _warrior_fire_sword(t, duration, rng):
    # 烈火剑法: ignition crackle and wavering flame bed.
    noise = rng.uniform(-1.0, 1.0)
    bed = math.sin(TAU * (165.0 * t + 140.0 * t * t / duration)) * 0.48
    flutter = 0.65 + 0.35 * math.sin(TAU * 11.0 * t)
    crackle = (1.0 if rng.random() < 0.06 else 0.0) * rng.uniform(-1.0, 1.0) * 0.6
    whoosh = math.sin(math.pi * min(1.0, t / 0.30)) * 0.28 * noise
    return _envelope(t, duration, 0.025, 0.26) * (bed * flutter + whoosh + crackle + noise * 0.16)


def _warrior_fire_burst(t, duration, rng):
    # 烈火引爆: detonating flame with sub boom and spark tail.
    phase = 74.0 * t + 42.0 * (1.0 - math.exp(-t / 0.10)) * 0.35
    boom = math.sin(TAU * phase) * math.exp(-t / 0.16)
    blast = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.055) * 0.9
    crackle = (1.0 if rng.random() < 0.05 else 0.0) * rng.uniform(-1.0, 1.0) * math.exp(-t / 0.30) * 0.6
    hiss = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.24) * 0.22
    return _envelope(t, duration, 0.004, 0.30) * (boom * 1.05 + blast * 0.65 + crackle + hiss)


def _warrior_charge(t, duration, rng):
    # 野蛮冲撞: shoulder rush wind followed by a body thud.
    wind = sum(rng.uniform(-1.0, 1.0) for _ in range(3)) / 3.0
    push = 0.55 + 0.45 * min(1.0, t / 0.16)
    thud = 0.0
    if t >= 0.16:
        local = t - 0.16
        thud = (math.sin(TAU * 84.0 * local) * math.exp(-local / 0.075)
                + rng.uniform(-1.0, 1.0) * math.exp(-local / 0.02) * 0.6)
    rush = math.sin(TAU * (150.0 * t + 280.0 * t * t / duration)) * 0.35
    return _envelope(t, duration, 0.02, 0.14) * (wind * push * 0.75 + rush + thud * 0.95)


def _warrior_sky_cleave(t, duration, rng):
    # 开天斩: rising steel flash then a heavy split-earth impact.
    flash = math.sin(TAU * (260.0 * t + 2400.0 * t * t / 0.2)) * math.exp(-t / 0.045) * 0.45
    boom = 0.0
    ring = 0.0
    if t >= 0.07:
        local = t - 0.07
        boom = math.sin(TAU * (66.0 - 26.0 * local) * local) * math.exp(-local / 0.19)
        ring = (math.sin(TAU * 392.0 * local) + 0.5 * math.sin(TAU * 587.0 * local)) * math.exp(-local / 0.24)
    crack = rng.uniform(-1.0, 1.0) * math.exp(-max(0.0, t - 0.07) / 0.04) * (1.0 if t >= 0.07 else 0.0)
    return _envelope(t, duration, 0.006, 0.34) * (flash + boom * 1.0 + ring * 0.42 + crack * 0.65)


def _warrior_sun_chase(t, duration, rng):
    # 逐日剑法: roaring fire wave with a bright crest shimmer.
    noise = rng.uniform(-1.0, 1.0)
    smooth = sum(rng.uniform(-1.0, 1.0) for _ in range(4)) / 4.0
    swell = _envelope(t, duration, 0.10, 0.34)
    roar = smooth * (0.55 + 0.25 * math.sin(TAU * 6.0 * t))
    bed = math.sin(TAU * (110.0 * t + 190.0 * t * t / duration)) * 0.45
    crest = math.sin(TAU * (660.0 * t + 320.0 * t * t / duration)) * math.exp(-((t - 0.26) ** 2) / 0.016) * 0.35
    crackle = (1.0 if rng.random() < 0.05 else 0.0) * rng.uniform(-1.0, 1.0) * 0.45
    return swell * (roar * 1.05 + bed + crest + noise * 0.18 + crackle)


def _warrior_stun(t, duration, rng):
    # 野蛮冲撞命中: inharmonic helmet-clang with dizzy wobble.
    wobble = 0.6 + 0.4 * math.sin(TAU * 9.0 * t)
    clang = (math.sin(TAU * 610.0 * t) + 0.6 * math.sin(TAU * 930.0 * t)
             + 0.4 * math.sin(TAU * 1270.0 * t)) * math.exp(-t / 0.13)
    knock = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.018) * 0.7
    pulse = math.sin(TAU * 180.0 * t) * math.exp(-t / 0.16) * 0.35
    return _envelope(t, duration, 0.003, 0.18) * (clang * 0.55 * wobble + knock + pulse)


def _warrior_flame_wheel(t, duration, rng):
    # 焰轮斩: rotating fire arc with tremolo whoosh and embers.
    spin = 0.62 + 0.38 * math.sin(TAU * 12.0 * t)
    sweep = math.sin(TAU * (300.0 * t + 240.0 * t * t / duration))
    air = rng.uniform(-1.0, 1.0) * spin
    crackle = (1.0 if rng.random() < 0.05 else 0.0) * rng.uniform(-1.0, 1.0) * 0.5
    warm = math.sin(TAU * 174.0 * t) * math.exp(-t / 0.20) * 0.45
    return _envelope(t, duration, 0.02, 0.26) * (sweep * 0.45 * spin + air * 0.48 + warm + crackle)


def _warrior_moon_cleave(t, duration, rng):
    # 月弧斩: cool airy crescent whisper with a soft high bell.
    air = rng.uniform(-1.0, 1.0)
    swell = math.sin(math.pi * min(1.0, t / duration)) ** 1.1
    sweep = math.sin(TAU * (900.0 * t - 320.0 * t * t / duration)) * 0.32
    bell = (math.sin(TAU * 1174.66 * t) + 0.5 * math.sin(TAU * 1567.98 * t)) * math.exp(-t / 0.14) * 0.32
    return swell * (air * 0.42 + sweep * 0.5 + bell)


def _warrior_iron_vow(t, duration, rng):
    # 守夜壁垒: stone-set shield pulse and warm rising guard bell.
    thump = math.sin(TAU * 72.0 * t) * math.exp(-t / 0.11) * 0.85
    stone = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.035) * 0.35
    total = 0.0
    for offset, frequency, level in ((0.02, 196.0, 0.8), (0.07, 293.66, 0.75), (0.12, 392.0, 0.6)):
        local = t - offset
        if local >= 0:
            total += math.sin(TAU * frequency * local) * math.exp(-local / 0.22) * level
    return _envelope(t, duration, 0.01, 0.24) * (thump + stone + total * 0.55)


def _step_stone(pitch):
    # Hard-soled heel on flagstones: low body, bright grit tick and a short scuff.
    def synth(t, duration, rng):
        heel = math.sin(TAU * pitch * t) * math.exp(-t / 0.022)
        tick = math.sin(TAU * pitch * 9.4 * t) * math.exp(-t / 0.007) * 0.42
        grit = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.018) * 0.5
        scuff = ((rng.uniform(-1.0, 1.0) + rng.uniform(-1.0, 1.0)) * 0.5
                 * math.exp(-t / 0.04) * 0.25)
        return _envelope(t, duration, 0.002, 0.045) * (heel * 0.6 + tick + grit + scuff)
    return synth


def _step_wood(pitch):
    # Hollow plank knock with a wood-grain transient.
    def synth(t, duration, rng):
        hollow = math.sin(TAU * pitch * t) * math.exp(-t / 0.03)
        knock = math.sin(TAU * pitch * 2.62 * t) * math.exp(-t / 0.016) * 0.45
        grain = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.009) * 0.4
        return _envelope(t, duration, 0.002, 0.055) * (hollow * 0.75 + knock + grain)
    return synth


def _step_grass(softness):
    # Soft brush of averaged noise over soil with a muted low body and tiny twig tick.
    def synth(t, duration, rng):
        rustle = sum(rng.uniform(-1.0, 1.0) for _ in range(3)) / 3.0
        rustle *= math.exp(-t / 0.035) * 0.9
        root = math.sin(TAU * 74.0 * softness * t) * math.exp(-t / 0.03) * 0.45
        twig = 0.0
        if t > 0.018:
            local = t - 0.018
            twig = math.sin(TAU * 620.0 * local) * math.exp(-local / 0.006) * 0.12
        return _envelope(t, duration, 0.012, 0.065) * (rustle + root + twig)
    return synth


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


def _ui_map_open(t, duration, rng):
    # Unfurling parchment followed by a low, warm cartographer's bell.
    noise = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.055) * 0.22
    fold = math.sin(TAU * (170.0 + 120.0 * t) * t) * math.exp(-t / 0.07) * 0.3
    bell = math.sin(TAU * 392.0 * t) * math.exp(-t / 0.10) * 0.50
    overtone = math.sin(TAU * 587.33 * t) * math.exp(-t / 0.07) * 0.24
    return _envelope(t, duration, 0.004, 0.10) * (noise + fold + bell + overtone)


def _ui_map_close(t, duration, rng):
    # Paper fold with a soft closing latch.
    noise = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.03) * 0.3
    fold = math.sin(TAU * (360.0 - 160.0 * t) * t) * math.exp(-t / 0.04) * 0.55
    latch = math.sin(TAU * 880.0 * t) * math.exp(-t / 0.012) * 0.2
    return _envelope(t, duration, 0.002, 0.06) * (noise + fold + latch)


def _ui_map_tab(t, duration, rng):
    # Wooden tab tap with a short paper swish.
    tap = math.sin(TAU * 640.0 * t) * math.exp(-t / 0.014) * 0.7
    swish = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.025) * 0.22
    return _envelope(t, duration, 0.001, 0.035) * (tap + swish)


def _ui_map_pin(t, duration, rng):
    # Dagger pin pressed into parchment.
    point = math.sin(TAU * 1320.0 * t) * math.exp(-t / 0.009) * 0.8
    body = math.sin(TAU * 480.0 * t) * math.exp(-t / 0.03) * 0.45
    return _envelope(t, duration, 0.001, 0.045) * (point + body)


def _ui_travel_cast(t, duration, rng):
    # Rising月脉 rune sweep that lifts into a bright chime.
    phase = t / duration
    sweep = math.sin(TAU * (220.0 + 520.0 * phase * phase) * t) * (0.35 + 0.45 * phase)
    shimmer = math.sin(TAU * 1318.5 * t) * math.exp(-t / 0.14) * 0.22 * phase
    air = rng.uniform(-1.0, 1.0) * 0.10 * phase
    return _envelope(t, duration, 0.03, 0.18) * (sweep * 0.6 + shimmer + air)


def _ui_travel_arrive(t, duration, rng):
    # Soft landing: reversed two-note chime with a low stone settle.
    total = 0.0
    for offset, frequency, level in ((0.0, 587.33, 0.7), (0.07, 440.0, 0.6)):
        local = t - offset
        if local >= 0:
            total += math.sin(TAU * frequency * local) * math.exp(-local / 0.09) * level
    settle = math.sin(TAU * 110.0 * t) * math.exp(-t / 0.06) * 0.5
    return _envelope(t, duration, 0.004, 0.14) * (total + settle)


def _ui_waypoint_unlock(t, duration, rng):
    # Rune activation: three ascending bells plus a breath of air.
    total = 0.0
    for offset, frequency, level in ((0.0, 523.25, 0.7), (0.09, 659.25, 0.7), (0.18, 783.99, 0.85)):
        local = t - offset
        if local >= 0:
            total += math.sin(TAU * frequency * local) * math.exp(-local / 0.16) * level
    air = rng.uniform(-1.0, 1.0) * math.exp(-t / 0.18) * 0.10
    return _envelope(t, duration, 0.008, 0.20) * (total * 0.6 + air)


def _ui_nav_start(t, duration, rng):
    # Compass tick and an upward cue for auto-pathing.
    tick = math.sin(TAU * 1040.0 * t) * math.exp(-t / 0.008) * 0.55
    cue = math.sin(TAU * (360.0 + 380.0 * t) * t) * math.exp(-t / 0.05) * 0.45
    return _envelope(t, duration, 0.002, 0.06) * (tick + cue)


def _ui_nav_arrive(t, duration, rng):
    # Two-step arrival confirm.
    total = 0.0
    for offset, frequency, level in ((0.0, 659.25, 0.7), (0.075, 880.0, 0.65)):
        local = t - offset
        if local >= 0:
            total += math.sin(TAU * frequency * local) * math.exp(-local / 0.07) * level
    return _envelope(t, duration, 0.004, 0.09) * total


def _ui_nav_cancel(t, duration, rng):
    # Muted falling tick that ends pathing.
    tone = math.sin(TAU * (520.0 - 220.0 * t) * t) * math.exp(-t / 0.035)
    click = math.sin(TAU * 1100.0 * t) * math.exp(-t / 0.006) * 0.3
    return _envelope(t, duration, 0.001, 0.045) * (tone * 0.7 + click)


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
        "relic": (0.96, _relic),
        "pickup": (0.22, _pickup),
        "clear": (0.65, _clear),
        "skill_warrior": (0.58, _skill_warrior),
        "skill_mage": (0.55, _skill_mage),
        "skill_taoist": (0.62, _skill_taoist),
        "warrior_slaughter": (0.24, _warrior_slaughter),
        "warrior_trance": (0.62, _warrior_trance),
        "warrior_half_moon": (0.42, _warrior_half_moon),
        "warrior_pierce": (0.34, _warrior_pierce),
        "warrior_fire_sword": (0.55, _warrior_fire_sword),
        "warrior_fire_burst": (0.62, _warrior_fire_burst),
        "warrior_charge": (0.46, _warrior_charge),
        "warrior_sky_cleave": (0.72, _warrior_sky_cleave),
        "warrior_sun_chase": (0.80, _warrior_sun_chase),
        "warrior_stun": (0.36, _warrior_stun),
        "warrior_flame_wheel": (0.50, _warrior_flame_wheel),
        "warrior_moon_cleave": (0.36, _warrior_moon_cleave),
        "warrior_iron_vow": (0.50, _warrior_iron_vow),
        "boss_meteor": (0.50, _boss_meteor),
        "boss_ring": (0.52, _boss_ring),
        "boss_intro": (1.55, _boss_intro),
        "boss_enrage": (1.36, _boss_enrage),
        "boss_death": (2.45, _boss_death),
        "step_grass_1": (0.13, _step_grass(1.0)),
        "step_grass_2": (0.13, _step_grass(0.86)),
        "step_stone_1": (0.11, _step_stone(96.0)),
        "step_stone_2": (0.11, _step_stone(112.0)),
        "step_wood_1": (0.14, _step_wood(184.0)),
        "step_wood_2": (0.14, _step_wood(208.0)),
    },
    "ui": {
        "tap": (0.06, _ui_tap),
        "cancel": (0.04, _ui_cancel),
        "ready": (0.14, _ui_ready),
        "use": (0.32, _ui_use),
        "lock": (0.12, _ui_lock),
        "split": (0.14, _ui_split),
        "salvage": (0.34, _ui_salvage),
        "enhance": (0.36, _ui_enhance),
        "map_open": (0.30, _ui_map_open),
        "map_close": (0.14, _ui_map_close),
        "map_tab": (0.08, _ui_map_tab),
        "map_pin": (0.11, _ui_map_pin),
        "travel_cast": (0.50, _ui_travel_cast),
        "travel_arrive": (0.42, _ui_travel_arrive),
        "waypoint_unlock": (0.62, _ui_waypoint_unlock),
        "nav_start": (0.16, _ui_nav_start),
        "nav_arrive": (0.24, _ui_nav_arrive),
        "nav_cancel": (0.12, _ui_nav_cancel),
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
    parser.add_argument("--output", type=Path, default=Path(__file__).resolve().parent)
    args = parser.parse_args()
    for path in build(args.output):
        print(f"{path.name}: {path.stat().st_size} bytes")


if __name__ == "__main__":
    main()
