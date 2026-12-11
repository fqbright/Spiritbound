#!/usr/bin/env python3
"""Deterministic Xianxia audio asset generator for Milestone #028.

Synthesizes clean 16-bit signed PCM mono WAVs at 44100 Hz with zero DC offset,
normalized headroom (peak <= 0.85), and smooth fade-in/fade-out envelopes
(zero clicks/pops) using only Python stdlib modules.
"""

import math
import os
import random
import struct
import wave

SAMPLE_RATE = 44100
TWO_PI = 2.0 * math.pi


def _clamp(val: float, lo: float = -1.0, hi: float = 1.0) -> float:
    if val < lo:
        return lo
    if val > hi:
        return hi
    return val


def _remove_dc(samples: list[float]) -> list[float]:
    if not samples:
        return samples
    mean = sum(samples) / len(samples)
    return [s - mean for s in samples]


def _apply_fades(samples: list[float], fade_in_ms: float = 4.0, fade_out_ms: float = 12.0) -> list[float]:
    n = len(samples)
    fi = min(n // 2, int(SAMPLE_RATE * fade_in_ms / 1000.0))
    fo = min(n // 2, int(SAMPLE_RATE * fade_out_ms / 1000.0))
    out = list(samples)
    for i in range(fi):
        w = 0.5 * (1.0 - math.cos(math.pi * i / max(1, fi)))
        out[i] *= w
    for i in range(fo):
        w = 0.5 * (1.0 - math.cos(math.pi * i / max(1, fo)))
        out[n - 1 - i] *= w
    return out


def _normalize(samples: list[float], target_peak: float = 0.82) -> list[float]:
    peak = max((abs(s) for s in samples), default=0.0)
    if peak <= 1e-9:
        return samples
    scale = target_peak / peak
    return [_clamp(s * scale, -0.95, 0.95) for s in samples]


def _write_wav(path: str, samples: list[float], target_peak: float = 0.82,
               fade_in_ms: float = 4.0, fade_out_ms: float = 12.0,
               seamless_loop: bool = False) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    clean = _remove_dc(samples)
    if seamless_loop:
        blend_n = min(16, len(clean) // 4)
        if blend_n > 0:
            mid = 0.5 * (clean[0] + clean[-1])
            delta_start = mid - clean[0]
            delta_end = mid - clean[-1]
            for i in range(blend_n):
                w = 0.5 * (1.0 + math.cos(math.pi * i / blend_n))
                clean[i] += delta_start * w
                clean[len(clean) - 1 - i] += delta_end * w
        clean = _normalize(clean, target_peak=target_peak)
    else:
        clean = _apply_fades(clean, fade_in_ms=fade_in_ms, fade_out_ms=fade_out_ms)
        clean = _normalize(clean, target_peak=target_peak)
        # Final tiny edge safety so exact first & last samples sit at 0
        if len(clean) >= 2:
            clean[0] = 0.0
            clean[-1] = 0.0
    pcm = bytearray()
    for s in clean:
        pcm.extend(struct.pack("<h", int(round(_clamp(s) * 32767.0))))
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(bytes(pcm))


def _add_taiko_hit(buf: list[float], start_sec: float, amp: float,
                   f_start: float, f_end: float, decay: float,
                   rng: random.Random, wrap: bool = False) -> None:
    n = len(buf)
    hit_len = int(SAMPLE_RATE * min(0.55, decay * 4.5))
    start_idx = int(start_sec * SAMPLE_RATE)
    phase = 0.0
    phase2 = 0.0
    for i in range(hit_len):
        t = i / SAMPLE_RATE
        # Pitch drops rapidly on drumhead strike
        freq = f_end + (f_start - f_end) * math.exp(-t * 28.0)
        phase += TWO_PI * freq / SAMPLE_RATE
        phase2 += TWO_PI * (freq * 1.58) / SAMPLE_RATE
        attack = 1.0 - math.exp(-t * 320.0)
        env = attack * math.exp(-t / decay)
        # Warm drumhead body + woody shell overtone + brief leather transient
        body = math.sin(phase) + 0.24 * math.sin(phase2) * math.exp(-t * 14.0)
        slap = (rng.uniform(-1.0, 1.0) * 0.28) * math.exp(-t * 110.0)
        val = amp * (body * env + slap)
        idx = start_idx + i
        if wrap:
            buf[idx % n] += val
        elif 0 <= idx < n:
            buf[idx] += val


def _add_wood_clapper(buf: list[float], start_sec: float, amp: float,
                      f_base: float, rng: random.Random, wrap: bool = False) -> None:
    n = len(buf)
    hit_len = int(SAMPLE_RATE * 0.09)
    start_idx = int(start_sec * SAMPLE_RATE)
    for i in range(hit_len):
        t = i / SAMPLE_RATE
        attack = 1.0 - math.exp(-t * 700.0)
        env = attack * math.exp(-t * 58.0)
        tone = (
            math.sin(TWO_PI * f_base * t)
            + 0.45 * math.sin(TWO_PI * (f_base * 1.62) * t) * math.exp(-t * 35.0)
            + 0.20 * math.sin(TWO_PI * (f_base * 2.41) * t) * math.exp(-t * 60.0)
        )
        click = rng.uniform(-1.0, 1.0) * 0.15 * math.exp(-t * 180.0)
        val = amp * (tone * env + click)
        idx = start_idx + i
        if wrap:
            buf[idx % n] += val
        elif 0 <= idx < n:
            buf[idx] += val


def gen_battle_tension_drums() -> list[float]:
    """8.0s non-rhythmic atmospheric Xianxia tension bed (zero beat grid).

    Blends seamlessly at any playback offset with all 5 battle scores (109-136 BPM):
    - Deep temple sub-drone (55 Hz fundamental + 82.5 Hz fifth harmonic) with
      integer-cycle breathing LFOs (0.25 Hz and 0.375 Hz).
    - Cyclic band-filtered mountain-storm wind swell.
    - Ultra-subtle diffuse inharmonic bronze/silk shimmer partials tucked >= 18 dB
      below the sub-rumble/wind bed.
    """
    rng = random.Random(30001)
    duration = 8.0
    n = int(SAMPLE_RATE * duration)
    buf = [0.0] * n

    # Generate cyclic white noise and pass through two-stage cyclic band-pass filter
    noise = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    lp_fast = 0.0
    lp_slow = 0.0
    # Warmup from tail so filter state at i=0 matches i=n-1 seamlessly
    warmup = min(4410, n)
    for k in range(n - warmup, n):
        w = noise[k]
        lp_fast = lp_fast * 0.90 + w * 0.10
        lp_slow = lp_slow * 0.985 + lp_fast * 0.015

    # Inharmonic temple bronze/silk shimmer frequencies quantized to exact 0.125 Hz bins
    # so all oscillators wrap seamlessly over 8.0s with zero phase discontinuity.
    shimmer_partials = [
        (233.125, 0.018, 0.125, 0.0),
        (369.875, 0.014, 0.250, 1.1),
        (521.375, 0.010, 0.125, 2.4),
        (719.625, 0.007, 0.250, 3.9),
    ]

    for i in range(n):
        t = i / SAMPLE_RATE

        # 1. Deep temple sub-drone (55 Hz + 82.5 Hz fifth + gentle 110 Hz warmth)
        # Integer-cycle breathing LFOs: 0.25 Hz (2 cycles) & 0.375 Hz (3 cycles)
        lfo_breath = 0.72 + 0.18 * math.sin(TWO_PI * 0.25 * t) + 0.10 * math.sin(TWO_PI * 0.375 * t + 0.8)
        lfo_fifth = 0.65 + 0.35 * math.sin(TWO_PI * 0.375 * t + 2.1)
        sub_drone = (
            0.52 * math.sin(TWO_PI * 55.0 * t)
            + 0.22 * math.sin(TWO_PI * 82.5 * t) * lfo_fifth
            + 0.08 * math.sin(TWO_PI * 110.0 * t)
        ) * lfo_breath

        # 2. Band-filtered mountain-storm wind swell
        w = noise[i]
        lp_fast = lp_fast * 0.90 + w * 0.10
        lp_slow = lp_slow * 0.985 + lp_fast * 0.015
        wind_band = lp_fast - lp_slow
        wind_swell = 0.55 + 0.30 * math.sin(TWO_PI * 0.125 * t - 0.6) + 0.15 * math.sin(TWO_PI * 0.25 * t + 1.4)
        wind = wind_band * 1.35 * wind_swell

        # 3. Diffuse bronze/silk atmospheric shimmer tucked >= 18 dB below drone/wind bed
        shimmer = 0.0
        for freq, amp, mod_hz, phase_off in shimmer_partials:
            mod = 0.55 + 0.45 * math.sin(TWO_PI * mod_hz * t + phase_off)
            shimmer += amp * mod * math.sin(TWO_PI * freq * t + phase_off * 0.5)

        buf[i] = sub_drone + wind + shimmer

    return buf


def gen_sfx_button() -> list[float]:
    """~90ms soft warm jade/bamboo click."""
    rng = random.Random(28002)
    n = int(SAMPLE_RATE * 0.090)
    buf = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        attack = 1.0 - math.exp(-t * 950.0)
        env = attack * math.exp(-t * 46.0)
        jade = (
            0.70 * math.sin(TWO_PI * 740.0 * t)
            + 0.38 * math.sin(TWO_PI * 1480.0 * t) * math.exp(-t * 25.0)
            + 0.18 * math.sin(TWO_PI * 2210.0 * t) * math.exp(-t * 55.0)
        )
        tap = rng.uniform(-1.0, 1.0) * 0.14 * math.exp(-t * 210.0)
        buf[i] = jade * env + tap
    return buf


def gen_sfx_tab_switch() -> list[float]:
    """~110ms delicate silk-brush / bamboo swipe."""
    rng = random.Random(28003)
    n = int(SAMPLE_RATE * 0.110)
    buf = [0.0] * n
    lp1 = 0.0
    lp2 = 0.0
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        # Silk brush: band-passed noise with smooth bell envelope
        u = t / 0.110
        brush_env = math.sin(math.pi * u) ** 1.4
        white = rng.uniform(-1.0, 1.0)
        lp1 = lp1 * 0.80 + white * 0.20
        lp2 = lp2 * 0.94 + lp1 * 0.06
        band = lp1 - lp2
        # Delicate ascending bamboo harmonic
        freq = 860.0 + 380.0 * u
        phase += TWO_PI * freq / SAMPLE_RATE
        tone_env = (1.0 - math.exp(-t * 450.0)) * math.exp(-t * 36.0)
        buf[i] = band * 0.65 * brush_env + 0.42 * math.sin(phase) * tone_env
    return buf


def gen_sfx_error() -> list[float]:
    """~180ms low muted woodblock double-thud."""
    rng = random.Random(28004)
    n = int(SAMPLE_RATE * 0.180)
    buf = [0.0] * n
    for start_sec, f0 in [(0.004, 295.0), (0.078, 220.0)]:
        start_idx = int(start_sec * SAMPLE_RATE)
        hit_len = int(SAMPLE_RATE * 0.088)
        for i in range(hit_len):
            idx = start_idx + i
            if idx >= n:
                break
            t = i / SAMPLE_RATE
            attack = 1.0 - math.exp(-t * 500.0)
            env = attack * math.exp(-t * 48.0)
            wood = (
                math.sin(TWO_PI * f0 * t)
                + 0.35 * math.sin(TWO_PI * (f0 * 1.47) * t) * math.exp(-t * 30.0)
            )
            knock = rng.uniform(-1.0, 1.0) * 0.12 * math.exp(-t * 160.0)
            buf[idx] += (wood * env + knock) * 0.75
    return buf


def gen_sfx_card_upgrade() -> list[float]:
    """~420ms ascending guzheng + bronze bell pentatonic shimmer."""
    rng = random.Random(28005)
    n = int(SAMPLE_RATE * 0.420)
    buf = [0.0] * n
    # D major pentatonic: D4, E4, F#4, A4, D5
    notes = [
        (0.005, 293.66, 0.36),
        (0.055, 329.63, 0.40),
        (0.105, 369.99, 0.44),
        (0.155, 440.00, 0.50),
        (0.205, 587.33, 0.62),
    ]
    for start_sec, freq, amp in notes:
        start_idx = int(start_sec * SAMPLE_RATE)
        for idx in range(start_idx, n):
            t = (idx - start_idx) / SAMPLE_RATE
            attack = 1.0 - math.exp(-t * 480.0)
            env = attack * math.exp(-t * 9.5)
            # Guzheng plucked string timbre: rich decaying harmonics
            pluck = (
                math.sin(TWO_PI * freq * t)
                + 0.48 * math.sin(TWO_PI * freq * 2.0 * t) * math.exp(-t * 6.0)
                + 0.25 * math.sin(TWO_PI * freq * 3.0 * t) * math.exp(-t * 12.0)
                + 0.12 * math.sin(TWO_PI * freq * 4.0 * t) * math.exp(-t * 18.0)
            )
            buf[idx] += amp * pluck * env

    # Shimmering bronze bell crown on the final note
    bell_start = int(0.205 * SAMPLE_RATE)
    for idx in range(bell_start, n):
        t = (idx - bell_start) / SAMPLE_RATE
        env = (1.0 - math.exp(-t * 300.0)) * math.exp(-t * 8.5)
        bell = (
            0.35 * math.sin(TWO_PI * 1174.66 * t)
            + 0.18 * math.sin(TWO_PI * 1760.0 * t) * math.exp(-t * 4.0)
            + 0.10 * math.sin(TWO_PI * 2349.32 * t) * math.exp(-t * 8.0)
        )
        shimmer = rng.uniform(-1.0, 1.0) * 0.04 * math.exp(-t * 35.0)
        buf[idx] += (bell * env + shimmer)
    return buf


def gen_sfx_equip() -> list[float]:
    """~220ms crisp metallic jade lock-in chime."""
    rng = random.Random(28006)
    n = int(SAMPLE_RATE * 0.220)
    buf = [0.0] * n
    # Initial metallic latch click at t=0.004s + jade ring at t=0.022s
    for i in range(n):
        t = i / SAMPLE_RATE
        # Latch click
        if t >= 0.003:
            tl = t - 0.003
            latch_env = (1.0 - math.exp(-tl * 1100.0)) * math.exp(-tl * 85.0)
            latch = (math.sin(TWO_PI * 1650.0 * tl) + 0.5 * math.sin(TWO_PI * 2890.0 * tl)) * latch_env
            latch += rng.uniform(-1.0, 1.0) * 0.18 * math.exp(-tl * 260.0)
            buf[i] += 0.55 * latch
        # Resonant jade lock-in dyad (A5 + E6)
        if t >= 0.020:
            tj = t - 0.020
            j_env = (1.0 - math.exp(-tj * 600.0)) * math.exp(-tj * 16.0)
            jade = (
                0.70 * math.sin(TWO_PI * 880.0 * tj)
                + 0.45 * math.sin(TWO_PI * 1318.51 * tj)
                + 0.22 * math.sin(TWO_PI * 2637.02 * tj) * math.exp(-tj * 12.0)
            )
            buf[i] += 0.65 * jade * j_env
    return buf


def gen_sfx_turn_start() -> list[float]:
    """~280ms warm resonant bronze temple chime."""
    n = int(SAMPLE_RATE * 0.280)
    buf = [0.0] * n
    f0 = 440.0
    partials = [
        (1.000, 0.70, 9.5),
        (2.000, 0.35, 13.0),
        (2.756, 0.20, 17.0),
        (3.980, 0.11, 22.0),
        (0.500, 0.25, 11.0),  # warm sub hum
    ]
    for i in range(n):
        t = i / SAMPLE_RATE
        attack = 1.0 - math.exp(-t * 360.0)
        val = 0.0
        for ratio, amp, decay in partials:
            val += amp * math.sin(TWO_PI * (f0 * ratio) * t) * math.exp(-t * decay)
        buf[i] = val * attack
    return buf


def gen_sfx_ultimate() -> list[float]:
    """~650ms deep mystical gong + rising pentatonic spirit chord."""
    rng = random.Random(28008)
    n = int(SAMPLE_RATE * 0.650)
    buf = [0.0] * n

    # 1. Deep bronze gong impact with blooming shimmer
    gong_partials = [
        (110.0, 0.75, 4.2),
        (164.8, 0.42, 4.8),
        (220.0, 0.36, 5.5),
        (311.1, 0.22, 6.2),
        (466.2, 0.16, 7.4),
        (659.3, 0.11, 8.8),
    ]
    lp_noise = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        attack = 1.0 - math.exp(-t * 140.0)
        # Slow shimmer modulation on gong upper partials
        shimmer_mod = 1.0 + 0.12 * math.sin(TWO_PI * 7.5 * t)
        val = 0.0
        for freq, amp, decay in gong_partials:
            mod = shimmer_mod if freq > 250.0 else 1.0
            val += amp * mod * math.sin(TWO_PI * freq * t) * math.exp(-t * decay)
        # Airy spirit whoosh swell
        white = rng.uniform(-1.0, 1.0)
        lp_noise = lp_noise * 0.90 + white * 0.10
        swell = math.sin(math.pi * min(1.0, t / 0.650)) ** 1.6
        buf[i] += val * attack + lp_noise * 0.14 * swell

    # 2. Rising pentatonic spirit chord (D4 -> A4 -> D5 -> F#5 -> A5)
    chord = [
        (0.030, 293.66, 0.28),
        (0.080, 440.00, 0.32),
        (0.135, 587.33, 0.38),
        (0.190, 739.99, 0.36),
        (0.245, 880.00, 0.42),
    ]
    for start_sec, freq, amp in chord:
        start_idx = int(start_sec * SAMPLE_RATE)
        for idx in range(start_idx, n):
            t = (idx - start_idx) / SAMPLE_RATE
            attack = 1.0 - math.exp(-t * 280.0)
            env = attack * math.exp(-t * 5.2)
            voice = (
                math.sin(TWO_PI * freq * t)
                + 0.32 * math.sin(TWO_PI * freq * 2.0 * t) * math.exp(-t * 6.0)
                + 0.14 * math.sin(TWO_PI * freq * 3.0 * t) * math.exp(-t * 10.0)
            )
            buf[idx] += amp * voice * env

    return buf


def main() -> None:
    repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    audio_dir = os.path.join(repo_root, "assets", "audio")
    sfx_dir = os.path.join(audio_dir, "sfx")

    assets = [
        (os.path.join(audio_dir, "battle_tension_drums.wav"), gen_battle_tension_drums(), 0.80, 6.0, 8.0, True),
        (os.path.join(sfx_dir, "sfx_button.wav"), gen_sfx_button(), 0.78, 2.0, 10.0, False),
        (os.path.join(sfx_dir, "sfx_tab_switch.wav"), gen_sfx_tab_switch(), 0.75, 3.0, 12.0, False),
        (os.path.join(sfx_dir, "sfx_error.wav"), gen_sfx_error(), 0.80, 2.0, 12.0, False),
        (os.path.join(sfx_dir, "sfx_card_upgrade.wav"), gen_sfx_card_upgrade(), 0.82, 3.0, 22.0, False),
        (os.path.join(sfx_dir, "sfx_equip.wav"), gen_sfx_equip(), 0.80, 2.0, 16.0, False),
        (os.path.join(sfx_dir, "sfx_turn_start.wav"), gen_sfx_turn_start(), 0.80, 3.0, 20.0, False),
        (os.path.join(sfx_dir, "sfx_ultimate.wav"), gen_sfx_ultimate(), 0.84, 4.0, 35.0, False),
    ]

    for path, samples, peak, fi, fo, seamless in assets:
        _write_wav(path, samples, target_peak=peak, fade_in_ms=fi, fade_out_ms=fo, seamless_loop=seamless)
        dur_ms = len(samples) * 1000.0 / SAMPLE_RATE
        print(f"Generated {os.path.relpath(path, repo_root)} ({dur_ms:.0f} ms, {len(samples)} samples)")


if __name__ == "__main__":
    main()
