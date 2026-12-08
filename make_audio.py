"""Build the game's sound effects   (run from the project root:  python make_audio.py)

  art_src/audio/game_start_original.mp3 -> assets/audio/game_start.wav   battle begins
  art_src/audio/tank_shoot_original.wav -> assets/audio/tank_shoot.wav   a tank fires
  art_src/audio/tank_hit_original.wav   -> assets/audio/tank_hit.wav     a tank takes damage

For each file: decode to 44.1 kHz stereo, trim the leading/trailing silence, fade the
ends (no clicks), level the loudness so the three sit together, save 16-bit PCM wav
(plays with zero latency in Godot).  Needs ffmpeg + numpy.
"""
import os
import subprocess
import wave

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "art_src", "audio")
OUT = os.path.join(HERE, "assets", "audio")
SR = 44100
WIN = SR // 100                              # 10 ms envelope windows

# source, output, start threshold dB, end threshold dB, lead-in ms, fade-out ms, target RMS dBFS
JOBS = [
    ("game_start_original.mp3", "game_start.wav", -40.0, -42.0, 5, 120, -20.0),
    ("tank_shoot_original.wav", "tank_shoot.wav", -40.0, -45.0, 3, 150, -16.0),
    ("tank_hit_original.wav", "tank_hit.wav", -40.0, -40.0, 5, 50, -18.0),
]
CEILING = 0.891                              # -1 dBFS


def decode(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-ac", "2", "-ar", str(SR), "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype=np.float32).reshape(-1, 2).copy()


def envelope(x):
    m = np.abs(x).max(axis=1)
    n = len(m) // WIN
    return m[:n * WIN].reshape(n, WIN).max(axis=1)


def process(src, dst, thr_start, thr_end, lead_ms, fade_ms, target_db):
    x = decode(os.path.join(SRC, src))
    env = envelope(x)
    pk = env.max()
    first = int(np.argmax(env > pk * 10 ** (thr_start / 20)))
    last = int(len(env) - 1 - np.argmax((env > pk * 10 ** (thr_end / 20))[::-1]))
    s = max(0, first * WIN - lead_ms * SR // 1000)
    e = min(len(x), (last + 1) * WIN)
    y = x[s:e].copy()
    nf = min(fade_ms * SR // 1000, len(y) // 2)
    y[-nf:] *= (0.5 + 0.5 * np.cos(np.linspace(0, np.pi, nf)))[:, None]      # fade out
    ni = min(3 * SR // 1000, len(y) // 4)
    y[:ni] *= np.linspace(0, 1, ni)[:, None]                                  # 3 ms fade in
    # loudness of the active part (frames above 10 % of the peak)
    env2 = envelope(y)
    act = np.concatenate([y[i * WIN:(i + 1) * WIN] for i in np.where(env2 > env2.max() * 0.1)[0]])
    rms = float(np.sqrt((act ** 2).mean()))
    gain = 10 ** (target_db / 20) / rms
    peak = float(np.abs(y).max())
    limited = peak * gain > CEILING
    if limited:
        gain = CEILING / peak
    y = np.clip(y * gain, -1.0, 1.0)
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, dst), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((y * 32767).round().astype("<i2").tobytes())
    print("%-16s %.2fs (was %.2fs)  active RMS %.1f dBFS  peak %.1f dBFS%s"
          % (dst, len(y) / SR, len(x) / SR, 20 * np.log10(np.sqrt((act * gain) ** 2).mean() + 1e-12),
             20 * np.log10(np.abs(y).max() + 1e-12), "  (peak-limited)" if limited else ""))


if __name__ == "__main__":
    for job in JOBS:
        process(*job)
