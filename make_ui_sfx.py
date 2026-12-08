"""Build two sound effects   (run from the project root:  python make_ui_sfx.py)

  -> assets/audio/ui_click.wav    a button is pressed
  -> assets/audio/explosion.wav   a shell lands (tank hit or not)

Both are synthesised (44.1 kHz mono 16-bit).  Replace the wav files with your own
recordings any time; scripts/sfx.gd sets their loudness.  Needs numpy + scipy.
"""
import os
import wave

import numpy as np
from scipy.signal import lfilter

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "assets", "audio")
SR = 44100
rng = np.random.default_rng(11)


def lowpass(x, cutoff):
    a = 1.0 - np.exp(-2.0 * np.pi * cutoff / SR)
    return lfilter([a], [1.0, a - 1.0], x)


def highpass(x, cutoff):
    return x - lowpass(x, cutoff)


def save(name, x, peak=0.85):
    x = x / np.abs(x).max() * peak
    n = len(x)
    f = min(int(0.01 * SR), n // 4)
    x[-f:] *= np.linspace(1.0, 0.0, f)          # no click at the end
    pcm = (np.clip(x, -1, 1) * 32767).astype("<i2")
    path = os.path.join(OUT, name)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    print("wrote", path, "%.2f s" % (n / SR))


# ---- UI click: a crisp tick + a short blip (70 ms)
n = int(0.07 * SR)
t = np.arange(n) / SR
tick = highpass(rng.standard_normal(n), 2500) * np.exp(-t / 0.004)
blip = (np.sin(2 * np.pi * 1500 * t) + 0.5 * np.sin(2 * np.pi * 2250 * t)) * np.exp(-t / 0.018)
click = tick * 0.5 + blip * 0.6
click[: int(0.0005 * SR)] *= np.linspace(0, 1, int(0.0005 * SR))
save("ui_click.wav", click)

# ---- explosion: sub thump + dark noise boom + gritty tail (1.1 s)
n = int(1.1 * SR)
t = np.arange(n) / SR
noise = rng.standard_normal(n)
thump_f = 38.0 + 90.0 * np.exp(-t / 0.05)                       # pitch drops
thump = np.sin(2 * np.pi * np.cumsum(thump_f) / SR) * np.exp(-t / 0.22)
boom = lowpass(noise, 700) * np.exp(-t / 0.28)                  # body of the blast
crack = highpass(lowpass(noise, 5000), 800) * np.exp(-t / 0.03)  # sharp front edge
debris = lowpass(noise * (rng.random(n) > 0.995), 2500) * np.exp(-t / 0.35)   # falling dirt
debris[: int(0.12 * SR)] = 0.0
boom_sig = thump * 0.9 + boom * 2.6 + crack * 0.8 + debris * 7.0
boom_sig[: int(0.001 * SR)] *= np.linspace(0, 1, int(0.001 * SR))
boom_sig = np.tanh(boom_sig * 0.9)                              # glue / soft clip
save("explosion.wav", boom_sig)
