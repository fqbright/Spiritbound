#!/usr/bin/env python3
"""Milestone #031 Audio Polish & Synthesis Tool.

1. Re-synthesizes Godot/assets/audio/battle_tension_drums.wav (44.1 kHz, 16-bit PCM,
   8.00s seamless cyclic loop, deterministic seed) with:
   - High-pass filtering below ~140 Hz (eliminates sub-bass 55 Hz drone & iPhone speaker mud)
   - Zero-beat-grid, non-rhythmic atmospheric tension bed using slow integer-cycle LFOs
     (0.125 / 0.25 / 0.375 Hz over 8.0s) so it never clashes with the 109-136 BPM
     battle_stage_0..4.wav tracks at any asynchronous fade-in offset
   - >= 70% spectral energy concentrated in 150 Hz - 2400 Hz using modal-neutral Xianxia
     textures: soft resonant war-drum skin air/body swell (~160-340 Hz), wind-through-bamboo
     mountain storm breath (~400-1400 Hz bandpass-modulated noise), and delicate temple
     bronze-bell shimmer (~1200-2200 Hz)
   - Smooth non-rhythmic envelope (50 ms RMS dynamic swing <= 5.0 dB)
   - Exact RMS normalization to -25.0 dBFS (within [-25.5, -24.5] dBFS)
   - Seamless cyclic boundary discontinuity < 0.002

2. Scans all 24 SFX WAVs under Godot/assets/audio/sfx/ and applies a clean 15 ms
   half-cosine tail fade to exact zero for any file whose terminal amplitude exceeds
   0.0005 (eliminating cutoff clicks/pops while preserving 16-bit PCM format).
"""

from __future__ import annotations
import cmath
import glob
import math
import os
import random
import struct
import wave

SAMPLE_RATE = 44100
LOOP_SECONDS = 8.0
TARGET_RMS_DBFS = -25.0
SFX_FADE_MS = 15.0
SFX_END_THRESHOLD = 0.0005


def _clamp_i16(val: float) -> int:
    iv = int(round(val))
    if iv < -32768:
        return -32768
    if iv > 32767:
        return 32767
    return iv


def _biquad_coeffs_hpf(fc: float, fs: float, q: float = 0.70710678) -> tuple[float, float, float, float, float]:
    w0 = 2.0 * math.pi * fc / fs
    cw = math.cos(w0)
    sw = math.sin(w0)
    alpha = sw / (2.0 * q)
    b0 = (1.0 + cw) * 0.5
    b1 = -(1.0 + cw)
    b2 = (1.0 + cw) * 0.5
    a0 = 1.0 + alpha
    a1 = -2.0 * cw
    a2 = 1.0 - alpha
    return b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0


def _biquad_coeffs_bpf(fc: float, fs: float, q: float) -> tuple[float, float, float, float, float]:
    w0 = 2.0 * math.pi * fc / fs
    cw = math.cos(w0)
    sw = math.sin(w0)
    alpha = sw / (2.0 * q)
    b0 = alpha
    b1 = 0.0
    b2 = -alpha
    a0 = 1.0 + alpha
    a1 = -2.0 * cw
    a2 = 1.0 - alpha
    return b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0


def _biquad_coeffs_lpf(fc: float, fs: float, q: float = 0.70710678) -> tuple[float, float, float, float, float]:
    w0 = 2.0 * math.pi * fc / fs
    cw = math.cos(w0)
    sw = math.sin(w0)
    alpha = sw / (2.0 * q)
    b0 = (1.0 - cw) * 0.5
    b1 = 1.0 - cw
    b2 = (1.0 - cw) * 0.5
    a0 = 1.0 + alpha
    a1 = -2.0 * cw
    a2 = 1.0 - alpha
    return b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0


def _apply_biquad_cyclic(samples: list[float], coeffs: tuple[float, float, float, float, float]) -> list[float]:
    """Filter a cyclic signal twice and keep the steady-state second period so boundaries wrap seamlessly."""
    b0, b1, b2, a1, a2 = coeffs
    n = len(samples)
    x1 = x2 = y1 = y2 = 0.0
    # Warm-up pass over one full loop
    for i in range(n):
        x0 = samples[i]
        y0 = b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1 = x1, x0
        y2, y1 = y1, y0
    # Steady-state pass
    out = [0.0] * n
    for i in range(n):
        x0 = samples[i]
        y0 = b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1 = x1, x0
        y2, y1 = y1, y0
        out[i] = y0
    return out


def _fft_radix2(buf: list[complex]) -> list[complex]:
    n = len(buf)
    a = list(buf)
    j = 0
    for i in range(1, n):
        bit = n >> 1
        while j & bit:
            j ^= bit
            bit >>= 1
        j ^= bit
        if i < j:
            a[i], a[j] = a[j], a[i]
    length = 2
    while length <= n:
        ang = -2.0 * math.pi / length
        wlen = complex(math.cos(ang), math.sin(ang))
        half = length >> 1
        for i in range(0, n, length):
            w = 1.0 + 0.0j
            for k in range(half):
                u = a[i + k]
                v = a[i + k + half] * w
                a[i + k] = u + v
                a[i + k + half] = u - v
                w *= wlen
        length <<= 1
    return a


def _spectral_band_ratios(samples: list[float], fs: int) -> tuple[float, float]:
    """Return (ratio_150_to_2400_hz, ratio_above_150_hz) using averaged Hann-windowed 4096-pt FFTs."""
    win_n = 4096
    hop = 4096
    hann = [0.5 * (1.0 - math.cos(2.0 * math.pi * i / (win_n - 1))) for i in range(win_n)]
    power = [0.0] * (win_n // 2 + 1)
    n = len(samples)
    count = 0
    for start in range(0, n - win_n + 1, hop):
        frame = [complex(samples[start + i] * hann[i], 0.0) for i in range(win_n)]
        spec = _fft_radix2(frame)
        for k in range(win_n // 2 + 1):
            c = spec[k]
            power[k] += c.real * c.real + c.imag * c.imag
        count += 1
    total = sum(power[1:]) + 1e-18
    e_band = 0.0
    e_above_150 = 0.0
    for k in range(1, win_n // 2 + 1):
        freq = k * fs / win_n
        if freq >= 150.0:
            e_above_150 += power[k]
            if freq <= 2400.0:
                e_band += power[k]
    return e_band / total, e_above_150 / total


def _windowed_rms_swing_db(samples: list[float], fs: int, window_ms: float = 50.0) -> tuple[float, float, float]:
    """Return (min_db, max_db, swing_db) across non-overlapping windows of window_ms."""
    win_n = max(1, int(round(fs * window_ms / 1000.0)))
    n = len(samples)
    dbs: list[float] = []
    for start in range(0, n - win_n + 1, win_n):
        sq = 0.0
        for i in range(start, start + win_n):
            v = samples[i]
            sq += v * v
        rms = math.sqrt(sq / win_n) + 1e-12
        dbs.append(20.0 * math.log10(rms))
    min_db = min(dbs)
    max_db = max(dbs)
    return min_db, max_db, max_db - min_db


def synthesize_battle_tension_drums(out_path: str) -> None:
    rng = random.Random(31031)
    n = int(round(SAMPLE_RATE * LOOP_SECONDS))

    # --- Layer 1: Continuous Resonant War-Drum Skin Air/Body Swell (~160 - 340 Hz) ---
    # Zero beat grid & zero discrete percussive transients: built from warm bandpass-filtered
    # skin-air noise plus subtle, continuous unpitched membrane-body resonance modulated by
    # slow integer-cycle LFOs (0.125 Hz = 1 cycle, 0.25 Hz = 2 cycles over 8.0s).
    drum_noise_a = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    drum_noise_b = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    skin_low = _apply_biquad_cyclic(drum_noise_a, _biquad_coeffs_bpf(215.0, SAMPLE_RATE, 1.6))
    skin_high = _apply_biquad_cyclic(drum_noise_b, _biquad_coeffs_bpf(310.0, SAMPLE_RATE, 1.9))

    drum_buf = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        # Slow, non-rhythmic breathing swells (staggered phases, exact integer cycles over 8.0s)
        swell_low = 0.86 + 0.14 * math.sin(2.0 * math.pi * 0.125 * t)
        swell_high = 0.86 + 0.14 * math.sin(2.0 * math.pi * 0.25 * t + 1.35)
        # Very gentle unpitched circular-membrane body resonance (ratio ~1.590, exact 0.125 Hz multiples)
        # Kept subtle beneath the filtered skin air so it remains modal-neutral against D/F/G scores.
        body_hum = (
            0.035 * math.sin(2.0 * math.pi * 172.0 * t)
            + 0.022 * math.sin(2.0 * math.pi * 273.5 * t + 0.7)
        ) * swell_low
        drum_buf[i] = 0.65 * skin_low[i] * swell_low + 0.45 * skin_high[i] * swell_high + body_hum

    # Band-shape the skin-swell layer cleanly above 155 Hz and below 1800 Hz
    drum_buf = _apply_biquad_cyclic(drum_buf, _biquad_coeffs_hpf(155.0, SAMPLE_RATE, 0.7071))
    drum_buf = _apply_biquad_cyclic(drum_buf, _biquad_coeffs_lpf(1800.0, SAMPLE_RATE, 0.7071))

    # --- Layer 2: Wind-Through-Bamboo Mountain Storm Breath (~400 - 1400 Hz) ---
    raw_noise_a = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    raw_noise_b = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    wind_low = _apply_biquad_cyclic(raw_noise_a, _biquad_coeffs_bpf(560.0, SAMPLE_RATE, 1.3))
    wind_mid = _apply_biquad_cyclic(raw_noise_b, _biquad_coeffs_bpf(1080.0, SAMPLE_RATE, 1.6))

    wind_buf = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        # Exact integer-cycle slow LFOs over 8.0s (0.25 Hz = 2 cycles, 0.375 Hz = 3 cycles)
        swell_a = 0.85 + 0.15 * math.sin(2.0 * math.pi * 0.25 * t + 2.4)
        swell_b = 0.85 + 0.15 * math.sin(2.0 * math.pi * 0.375 * t + 0.9)
        wind_buf[i] = 0.58 * wind_low[i] * swell_a + 0.42 * wind_mid[i] * swell_b

    # --- Layer 3: Continuous Delicate Temple Bronze-Bell Shimmer (~1200 - 2200 Hz) ---
    # Zero periodic strikes: continuous bowed singing-bowl / temple bronze mist using
    # bandpass shimmer noise + soft phase-staggered inharmonic bronze partials modulated
    # only by slow integer-cycle LFOs (0.125 / 0.25 / 0.375 Hz).
    bell_noise = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    bell_air = _apply_biquad_cyclic(bell_noise, _biquad_coeffs_bpf(1660.0, SAMPLE_RATE, 2.2))
    bell_buf = [0.0] * n
    # Exact 0.125 Hz integer-multiple frequencies so phase wraps cleanly across 8.0s
    bell_partials = [
        (1312.0, 0.38, 0.125, 0.8),
        (1684.5, 0.30, 0.250, 2.5),
        (2096.0, 0.22, 0.375, 4.1),
    ]
    for i in range(n):
        t = i / SAMPLE_RATE
        air_swell = 0.84 + 0.16 * math.sin(2.0 * math.pi * 0.125 * t + 3.6)
        partials_val = 0.0
        for freq, w, lfo_hz, phase_off in bell_partials:
            lfo = 0.80 + 0.20 * math.sin(2.0 * math.pi * lfo_hz * t + phase_off)
            partials_val += w * math.sin(2.0 * math.pi * freq * t) * lfo
        bell_buf[i] = 0.72 * bell_air[i] * air_swell + 0.08 * partials_val

    # Normalize each layer's relative RMS before blending so the mix balance is exact
    def _rms(arr: list[float]) -> float:
        return math.sqrt(sum(v * v for v in arr) / len(arr)) + 1e-18

    drum_rms = _rms(drum_buf)
    wind_rms = _rms(wind_buf)
    bell_rms = _rms(bell_buf)

    # Mix proportions: warm war-drum skin swell + bamboo mountain storm breath + bronze shimmer
    mix = [
        0.58 * (drum_buf[i] / drum_rms)
        + 0.42 * (wind_buf[i] / wind_rms)
        + 0.20 * (bell_buf[i] / bell_rms)
        for i in range(n)
    ]

    # Final master band-shaping: strict HPF at 145 Hz + gentle LPF at 2450 Hz
    mix = _apply_biquad_cyclic(mix, _biquad_coeffs_hpf(145.0, SAMPLE_RATE, 0.7071))
    mix = _apply_biquad_cyclic(mix, _biquad_coeffs_hpf(130.0, SAMPLE_RATE, 0.7071))
    mix = _apply_biquad_cyclic(mix, _biquad_coeffs_lpf(2450.0, SAMPLE_RATE, 0.7071))

    # Remove DC offset
    mean = sum(mix) / n
    mix = [s - mean for s in mix]

    # Tiny 32-frame cyclic micro-blend so boundary discontinuity is effectively 0.0
    blend_n = 32
    mid = 0.5 * (mix[0] + mix[-1])
    d_start = mid - mix[0]
    d_end = mid - mix[-1]
    for i in range(blend_n):
        w = 0.5 * (1.0 + math.cos(math.pi * i / blend_n))
        mix[i] += d_start * w
        mix[n - 1 - i] += d_end * w

    # Normalize exact RMS to TARGET_RMS_DBFS (-25.0 dBFS)
    cur_rms = _rms(mix)
    target_linear_rms = 10.0 ** (TARGET_RMS_DBFS / 20.0)
    scale = (target_linear_rms / cur_rms) * 32767.0
    q = [_clamp_i16(s * scale) for s in mix]

    # Write 16-bit mono PCM WAV
    pcm = struct.pack(f"<{n}h", *q)
    with wave.open(out_path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(pcm)

    # Verify quantized output metrics
    norm_samples = [v / 32767.0 for v in q]
    final_rms = _rms(norm_samples)
    final_db = 20.0 * math.log10(final_rms)
    peak_db = 20.0 * math.log10(max(abs(v) for v in norm_samples) + 1e-12)
    jump = abs(norm_samples[0] - norm_samples[-1])
    band_ratio, above_150_ratio = _spectral_band_ratios(norm_samples, SAMPLE_RATE)
    min_wdb, max_wdb, swing_db = _windowed_rms_swing_db(norm_samples, SAMPLE_RATE, 50.0)

    print(
        f"SYNTHESIZED {os.path.basename(out_path)}: "
        f"RMS={final_db:.2f} dBFS, Peak={peak_db:.2f} dBFS, "
        f"50ms_RMS=[{min_wdb:.2f}, {max_wdb:.2f}] dBFS (swing={swing_db:.2f} dB), "
        f"loop_jump={jump:.6f}, E[150-2400Hz]={band_ratio*100:.1f}%, E[>150Hz]={above_150_ratio*100:.1f}%"
    )
    assert -25.5 <= final_db <= -24.5, f"RMS out of target range: {final_db:.2f} dBFS"
    assert swing_db <= 5.0, f"50 ms RMS dynamic swing too high (rhythmic spikes?): {swing_db:.2f} dB"
    assert jump < 0.002, f"Loop boundary jump too high: {jump:.6f}"
    assert band_ratio >= 0.70, f"150-2400Hz energy too low: {band_ratio*100:.1f}%"
    assert above_150_ratio >= 0.70, f">150Hz energy too low: {above_150_ratio*100:.1f}%"


def fix_sfx_tail_fades(sfx_dir: str) -> None:
    wav_paths = sorted(glob.glob(os.path.join(sfx_dir, "*.wav")))
    repaired_count = 0
    for path in wav_paths:
        with wave.open(path, "rb") as wf:
            nc = wf.getnchannels()
            sw = wf.getsampwidth()
            sr = wf.getframerate()
            nf = wf.getnframes()
            if sw != 2:
                raise ValueError(f"Unsupported sample width {sw} in {path}")
            raw = wf.readframes(nf)

        interleaved = list(struct.unpack(f"<{nf * nc}h", raw))
        # Check terminal sample amplitude and tail smoothness (last 15 ms)
        fade_frames = min(nf // 3, max(16, int(round(sr * SFX_FADE_MS / 1000.0))))
        end_amp = max(abs(interleaved[(nf - 1) * nc + c]) for c in range(nc)) / 32767.0
        # Also check last 8 frames max amplitude to catch non-smooth tails
        tail_check_start = max(0, nf - 8)
        near_end_amp = max(
            abs(interleaved[i * nc + c])
            for i in range(tail_check_start, nf)
            for c in range(nc)
        ) / 32767.0

        if end_amp > SFX_END_THRESHOLD or near_end_amp > 0.005:
            start_frame = nf - fade_frames
            denom = max(1, fade_frames - 1)
            for i in range(fade_frames):
                t = i / denom
                w = 0.5 * (1.0 + math.cos(math.pi * t))
                frame_idx = start_frame + i
                for c in range(nc):
                    idx = frame_idx * nc + c
                    interleaved[idx] = _clamp_i16(interleaved[idx] * w)
            # Zero-clamp exact terminal frame
            for c in range(nc):
                interleaved[(nf - 1) * nc + c] = 0

            pcm = struct.pack(f"<{nf * nc}h", *interleaved)
            with wave.open(path, "wb") as wf:
                wf.setnchannels(nc)
                wf.setsampwidth(2)
                wf.setframerate(sr)
                wf.writeframes(pcm)
            repaired_count += 1
            after_amp = max(abs(interleaved[(nf - 1) * nc + c]) for c in range(nc)) / 32767.0
            print(f"FADE_TAIL   {os.path.basename(path):30s} end: {end_amp:.5f} -> {after_amp:.5f}")
        else:
            print(f"CLEAN_TAIL  {os.path.basename(path):30s} end: {end_amp:.5f}")

    print(f"Scanned {len(wav_paths)} SFX WAVs; repaired {repaired_count} tails.")


def main() -> None:
    godot_dir = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    audio_dir = os.path.join(godot_dir, "assets", "audio")
    sfx_dir = os.path.join(audio_dir, "sfx")
    tension_path = os.path.join(audio_dir, "battle_tension_drums.wav")

    synthesize_battle_tension_drums(tension_path)
    fix_sfx_tail_fades(sfx_dir)

    # Print verified acoustic tuck vs battle_stage_0..4.wav
    with wave.open(tension_path, "rb") as wf:
        nf = wf.getnframes()
        nc = wf.getnchannels()
        vals = struct.unpack(f"<{nf * nc}h", wf.readframes(nf))
    t_rms_db = 20.0 * math.log10(math.sqrt(sum(v * v for v in vals) / len(vals)) / 32767.0)

    print("\nAcoustic Tuck Verification vs battle_stage_0..4.wav:")
    for idx in range(5):
        p = os.path.join(audio_dir, f"battle_stage_{idx}.wav")
        with wave.open(p, "rb") as wf:
            nf = wf.getnframes()
            nc = wf.getnchannels()
            vals = struct.unpack(f"<{nf * nc}h", wf.readframes(nf))
        b_rms_db = 20.0 * math.log10(math.sqrt(sum(v * v for v in vals) / len(vals)) / 32767.0)
        # Boss Phase 2: battle = base + 1.0, tension = base - 2.5
        tuck_boss = (b_rms_db + 1.0) - (t_rms_db - 2.5)
        # Low-HP: battle = base - 2.5, tension = base - 4.5
        tuck_lowhp = (b_rms_db - 2.5) - (t_rms_db - 4.5)
        print(f"  battle_stage_{idx}.wav ({b_rms_db:.2f} dBFS): BossP2 tuck = {tuck_boss:.2f} dB, Low-HP tuck = {tuck_lowhp:.2f} dB")
        assert 6.0 <= tuck_boss <= 9.0, f"BossP2 tuck out of [6,9] dB: {tuck_boss:.2f}"
        assert 6.0 <= tuck_lowhp <= 9.0, f"Low-HP tuck out of [6,9] dB: {tuck_lowhp:.2f}"


if __name__ == "__main__":
    main()
