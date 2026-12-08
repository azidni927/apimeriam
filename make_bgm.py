"""Build the background-music loop   (run from the project root:  python make_bgm.py)

  -> assets/audio/bgm.wav   8-bar A-minor march loop, 22.05 kHz mono, seamless

This is the "Default BGM" (main menu + campaign screens), a synthesised track
(bass + pad + pluck arpeggio + drums).  The other tracks (shattered_dream, the_middle,
middle_finger_sanjou .ogg) are listed in scripts/audio_settings.gd (TRACKS).
Needs numpy + scipy.
"""
import os
import wave

import numpy as np
from scipy.signal import lfilter

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "assets", "audio", "bgm.wav")

SR = 22050
BPM = 100
BEAT = 60.0 / BPM
BARS = 8
N = int(round(BARS * 4 * BEAT * SR))      # loop length in samples
TAIL = SR * 3                              # ring-out that wraps around to the start
buf = np.zeros(N + TAIL)
rng = np.random.default_rng(7)


def hz(midi):
    return 440.0 * 2.0 ** ((midi - 69) / 12.0)


def put(t0, sig):
    i = int(round(t0 * SR))
    end = min(len(buf), i + len(sig))
    if end > i:
        buf[i:end] += sig[: end - i]


def lowpass(x, cutoff):
    a = 1.0 - np.exp(-2.0 * np.pi * cutoff / SR)     # one-pole low-pass
    return lfilter([a], [1.0, a - 1.0], x)


def highpass(x, cutoff):
    return x - lowpass(x, cutoff)


def saw(freq, n, detune=0.0):
    t = np.arange(n) / SR
    return 2.0 * ((freq * (1.0 + detune) * t) % 1.0) - 1.0


def env(n, attack, tau, release=0.02):
    t = np.arange(n) / SR
    e = np.exp(-t / tau) if tau > 0 else np.ones(n)
    e = e * np.minimum(1.0, t / max(attack, 1e-4))
    r = int(release * SR)
    if r > 0 and n > r:
        e[-r:] *= np.linspace(1.0, 0.0, r)
    return e


# ------------------------------------------------------------------ parts
# chord per bar: bass root, triad (midi)
AM = (45, (57, 60, 64))
F = (41, (53, 57, 60))
G = (43, (55, 59, 62))
E = (40, (52, 56, 59))
PROG = [AM, AM, F, G, AM, AM, F, E]


def bass(t0, midi, dur):
    n = int(dur * SR)
    s = lowpass(saw(hz(midi), n), 420) * env(n, 0.004, 0.22)
    put(t0, s * 0.55)


def pad(t0, notes, dur):
    n = int(dur * SR)
    s = np.zeros(n)
    for m in notes:
        s += saw(hz(m), n, 0.003) + saw(hz(m), n, -0.003)
    s = lowpass(s, 900) * env(n, 0.35, 0.0, 0.4) / (2 * len(notes))
    put(t0, s * 0.45)


def pluck(t0, midi, dur=0.5):
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = hz(midi)
    s = np.sin(2 * np.pi * f * t) + 0.35 * np.sin(2 * np.pi * 2 * f * t) + 0.15 * np.sin(2 * np.pi * 3 * f * t)
    put(t0, s * env(n, 0.003, 0.16) * 0.22)


def kick(t0):
    n = int(0.35 * SR)
    t = np.arange(n) / SR
    f = 45.0 + 110.0 * np.exp(-t / 0.035)
    phase = 2 * np.pi * np.cumsum(f) / SR
    put(t0, np.sin(phase) * np.exp(-t / 0.11) * 0.9)


def snare(t0):
    n = int(0.25 * SR)
    t = np.arange(n) / SR
    noise = highpass(rng.standard_normal(n), 1200) * np.exp(-t / 0.07)
    body = np.sin(2 * np.pi * 190 * t) * np.exp(-t / 0.05)
    put(t0, noise * 0.30 + body * 0.25)


def hat(t0, level=0.07):
    n = int(0.06 * SR)
    t = np.arange(n) / SR
    put(t0, highpass(rng.standard_normal(n), 5000) * np.exp(-t / 0.018) * level)


# ------------------------------------------------------------------ arrange
for bar, (root, triad) in enumerate(PROG):
    b0 = bar * 4 * BEAT
    pad(b0, triad, 4 * BEAT)

    # bass: driving eighths, octave jump on the off-beats
    for i in range(8):
        bass(b0 + i * BEAT / 2, root + (12 if i in (3, 7) else 0), BEAT / 2 * 0.95)

    # lead: eighth-note arpeggio over the triad (one octave up, higher in the 2nd half)
    up = 12 if bar < 4 else 24
    pattern = [0, 1, 2, 1, 0, 1, 2, 1] if bar % 2 == 0 else [2, 1, 0, 1, 2, 1, 0, 2]
    for i, idx in enumerate(pattern):
        pluck(b0 + i * BEAT / 2, triad[idx] + up)

    # drums
    for beat in range(4):
        tb = b0 + beat * BEAT
        if beat in (0, 2):
            kick(tb)
        else:
            snare(tb)
        hat(tb)
        hat(tb + BEAT / 2, 0.045)
    if bar % 2 == 1:
        kick(b0 + 3.5 * BEAT)       # push into the next bar

# fold the ring-out back onto the start so the loop is seamless
loop = buf[:N].copy()
loop[:TAIL] += buf[N:]
loop -= loop.mean()
loop = lowpass(loop, 9000)
loop *= 0.5 / np.abs(loop).max()   # peak -6 dBFS: leaves headroom under the sfx

pcm = (np.clip(loop, -1, 1) * 32767).astype("<i2")
os.makedirs(os.path.dirname(OUT), exist_ok=True)
with wave.open(OUT, "wb") as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(SR)
    w.writeframes(pcm.tobytes())
print("wrote", OUT, "%.1f s" % (N / SR), "%d KB" % (os.path.getsize(OUT) // 1024))
