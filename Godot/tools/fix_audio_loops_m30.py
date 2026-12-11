#!/usr/bin/env python3
"""Deterministic cyclic loop-boundary repair tool for Milestone #030.

Checks 16-bit PCM WAV files (mono or stereo) for loop-boundary step
discontinuity max_ch |s[0] - s[-1]| / 32767.0. When > 0.005, applies a 30 ms
equal-power cyclic overlap-add crossfade (folding the final L frames onto the
opening L frames with cos(0.5 * pi * t) / sin(0.5 * pi * t) weights, trimming
the folded tail, and removing DC offset), followed by a tiny 16-frame cyclic
seam micro-blend if needed so every looping WAV wraps cleanly with < 0.005
step discontinuity and zero audible click or timbre dip.
"""

import math
import os
import struct
import sys
import wave

THRESHOLD = 0.005
CROSSFADE_MS = 30.0
SEAM_MICRO_BLEND_FRAMES = 16


def _clamp_i16(val: float) -> int:
    iv = int(round(val))
    if iv < -32768:
        return -32768
    if iv > 32767:
        return 32767
    return iv


def _max_boundary_jump(channels: list[list[float]]) -> float:
    return max(abs(ch[0] - ch[-1]) / 32767.0 for ch in channels if len(ch) >= 2)


def repair_wav_loop(path: str, threshold: float = THRESHOLD, crossfade_ms: float = CROSSFADE_MS) -> tuple[float, float, bool]:
    with wave.open(path, "rb") as wf:
        nchannels = wf.getnchannels()
        sampwidth = wf.getsampwidth()
        framerate = wf.getframerate()
        nframes = wf.getnframes()
        if sampwidth != 2:
            raise ValueError(f"Unsupported sample width {sampwidth} in {path}; expected 16-bit PCM")
        raw = wf.readframes(nframes)

    interleaved = struct.unpack(f"<{nframes * nchannels}h", raw)
    channels: list[list[float]] = [
        [float(interleaved[i * nchannels + c]) for i in range(nframes)]
        for c in range(nchannels)
    ]

    before_jump = _max_boundary_jump(channels)
    if before_jump <= threshold:
        return before_jump, before_jump, False

    fade_frames = min(nframes // 4, max(32, int(round(framerate * crossfade_ms / 1000.0))))
    out_frames = nframes - fade_frames

    repaired_channels: list[list[float]] = []
    for ch in channels:
        out = ch[:out_frames]
        tail_start = nframes - fade_frames
        denom = max(1, fade_frames - 1)
        for i in range(fade_frames):
            t = i / denom
            w_tail = math.cos(0.5 * math.pi * t)
            w_head = math.sin(0.5 * math.pi * t)
            out[i] = ch[tail_start + i] * w_tail + ch[i] * w_head

        # Remove DC offset cleanly
        mean = sum(out) / len(out)
        out = [s - mean for s in out]

        # If high-frequency slope across the natural seam still exceeds 0.002,
        # apply a tiny 0.36ms raised-cosine cyclic boundary micro-blend.
        if abs(out[0] - out[-1]) / 32767.0 > 0.002:
            blend_n = min(SEAM_MICRO_BLEND_FRAMES, len(out) // 8)
            if blend_n > 0:
                mid = 0.5 * (out[0] + out[-1])
                delta_start = mid - out[0]
                delta_end = mid - out[-1]
                for i in range(blend_n):
                    w = 0.5 * (1.0 + math.cos(math.pi * i / blend_n))
                    out[i] += delta_start * w
                    out[len(out) - 1 - i] += delta_end * w

        repaired_channels.append(out)

    # Quantize to 16-bit signed PCM and write back
    pcm = bytearray(out_frames * nchannels * 2)
    offset = 0
    for i in range(out_frames):
        for c in range(nchannels):
            struct.pack_into("<h", pcm, offset, _clamp_i16(repaired_channels[c][i]))
            offset += 2

    with wave.open(path, "wb") as wf:
        wf.setnchannels(nchannels)
        wf.setsampwidth(2)
        wf.setframerate(framerate)
        wf.writeframes(bytes(pcm))

    # Re-read quantized boundary jump for exact reporting
    q_channels = [
        [float(_clamp_i16(repaired_channels[c][0])), float(_clamp_i16(repaired_channels[c][-1]))]
        for c in range(nchannels)
    ]
    after_jump = _max_boundary_jump(q_channels)
    return before_jump, after_jump, True


def main() -> None:
    repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    audio_dir = os.path.join(repo_root, "assets", "audio")
    if len(sys.argv) > 1:
        targets = [os.path.abspath(p) for p in sys.argv[1:]]
    else:
        loop_names = (
            [f"map_biome_{i}.wav" for i in range(6)]
            + [f"battle_stage_{i}.wav" for i in range(5)]
            + ["battle_tension_drums.wav"]
        )
        targets = [os.path.join(audio_dir, name) for name in loop_names]

    for path in targets:
        if not os.path.exists(path):
            print(f"MISSING {path}")
            continue
        before, after, changed = repair_wav_loop(path)
        status = "REPAIRED" if changed else "CLEAN   "
        print(f"{status} {os.path.basename(path):26s} jump: {before:.5f} -> {after:.5f}")


if __name__ == "__main__":
    main()
