#!/usr/bin/env python3
"""Generates the call-progress tones in assets/tones.

Pure math (sine waves), no samples or recordings, so the output is free of
third-party rights. Deterministic: re-run after changing a cadence.
16 kHz mono 16-bit PCM WAV, one cadence period per file (loop it in the app).

Usage: python3 scripts/gen-call-tones.py [output-dir]
"""
import math
import os
import struct
import sys
import wave

ROOT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "assets", "tones")
RATE = 16000


def tone(freqs, secs, amp=0.35, am=None):
    """Sum of sines with 5 ms fades; `am` = (rate Hz, depth) amplitude modulation."""
    n, ramp = int(RATE * secs), int(RATE * 0.005)
    out = []
    for i in range(n):
        t = i / RATE
        s = sum(math.sin(2 * math.pi * f * t) for f in freqs) / len(freqs)
        if am:
            rate, depth = am
            s *= (1 - depth) + depth * math.sin(2 * math.pi * rate * t)
        out.append(s * amp * min(1, i / ramp, (n - 1 - i) / ramp))
    return out


def sil(secs):
    return [0.0] * int(RATE * secs)


def write(name, samples):
    with wave.open(os.path.join(ROOT, name), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s)) * 32767)) for s in samples))


os.makedirs(ROOT, exist_ok=True)
# Japan (NTT style): ringback 400 Hz × 16 Hz modulation, 1 s on / 2 s off; busy 400 Hz 0.5 / 0.5 s.
write("ringback-jp.wav", tone([400], 1.0, 0.32, am=(16, 0.45)) + sil(2.0))
write("busy-jp.wav", tone([400], 0.5) + sil(0.5))
# North America (precise tone plan): ringback 440 + 480 Hz 2 / 4 s; busy 480 + 620 Hz 0.5 / 0.5 s.
write("ringback-us.wav", tone([440, 480], 2.0, 0.3) + sil(4.0))
write("busy-us.wav", tone([480, 620], 0.5) + sil(0.5))
# Generic: reconnect beep every 4 s, two short beeps at call end.
write("reconnect.wav", tone([440], 0.2, 0.25) + sil(3.8))
write("call-end.wav", tone([425], 0.15) + sil(0.1) + tone([425], 0.15) + sil(0.3))
