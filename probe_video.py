"""Probe the source video: camera static? find static tank segments?"""
import cv2
import numpy as np

V = r"C:\Users\SUPER\Videos\Captures\TANKOMA BATTLE by mikemikegunsou - Google Chrome 2026-11-20 00-29-25.mp4"
cap = cv2.VideoCapture(V)
n = int(cap.get(cv2.CAP_PROP_FRAME_COUNT))
print("frames", n)

# tank region (right tank), generous box in 1376x736
TX0, TX1, TY0, TY1 = 880, 1180, 340, 600
# background region far from both tanks (top hills)
BX0, BX1, BY0, BY1 = 300, 700, 60, 260


def grab(p):
    cap.set(cv2.CAP_PROP_POS_FRAMES, p)
    ok, fr = cap.read()
    return fr if ok else None


# 1) camera check: background diff between far-apart frames
a, b = grab(44), grab(700)
bg_diff = np.abs(a[BY0:BY1, BX0:BX1].astype(int) - b[BY0:BY1, BX0:BX1].astype(int)).mean()
print("background mean abs diff f44 vs f700: %.2f" % bg_diff)

# 2) per-frame diff of tank region vs previous, to find static runs
prev = None
runs = []
run_start = None
diffs = []
for p in range(0, n, 2):
    fr = grab(p)
    if fr is None:
        break
    reg = fr[TY0:TY1, TX0:TX1].astype(np.int16)
    if prev is not None:
        d = np.abs(reg - prev).mean()
        diffs.append((p, d))
        static = d < 0.6
        if static and run_start is None:
            run_start = p
        elif not static and run_start is not None:
            if p - run_start >= 12:
                runs.append((run_start, p))
            run_start = None
    prev = reg
if run_start is not None and n - run_start >= 12:
    runs.append((run_start, n))
print("static runs (>=12 frames apart, sampled every 2):")
for s, e in runs:
    print("  ", s, "-", e, " len~", e - s)

# print a few diffs for sanity
print("sample diffs:", [(p, round(float(d), 2)) for p, d in diffs[:20]])
cap.release()
