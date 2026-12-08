"""Generate game assets for the 4th tank type (v5 heavy, "Sand Tank 1").

Source art (produced by extract_v5.py + split_v5.py from video frame 350):
  assets/src2_hull.png     130x99 hull without barrel
  assets/src2_barrel.png   49x29 barrel straightened, base edge at left, centered

Geometry (must match gen_scenes.py TEAMS row and the tank.gd exports):
  hull     72x55  (uniform scale K = 72/130 = 0.5538)
  socket   (97, 34.5) native  ->  PIVOT_OFF = (32*K, -15*K) = (17.72, -8.31)
  barrel   round(49*K) x round(29*K) = 27x16  ->  BARREL_LEN = 27

Measured animation constants (native coords, see measure_v5.py):
  wheels   (40.3, 76.1), (86.9, 76.5)  r=10   yellow road-wheel hubs
  treads   rows 88..97, cleat period 8 px (phase step 3 -> seamless over 8 frames)
  exhaust  rear deck at (20, 44), base of the baked blue smoke plume

Run: python make_assets_v5.py
"""
import os
import math
import numpy as np
from PIL import Image, ImageDraw

from make_assets import _hue_shift, _rotate_wheel, _hit_flash

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "assets")
SRC_HULL = os.path.join(OUT, "src2_hull.png")
SRC_BARREL = os.path.join(OUT, "src2_barrel.png")

KEY = "enemy3"
HUE = 48.0                      # sand/gold: distinct from rust(14) and steel(218)

GAME_W, GAME_H = 72, 55
K = GAME_W / 130.0              # uniform scale of the native 130x99 art
SOCKET = (97.0, 34.5)           # barrel base center in native hull coords

WHEELS = [(40.3, 76.1), (86.9, 76.5)]
WHEEL_R = 10.0
TREAD_ROWS = (88, 98)           # bottom cleat band [y0:y1]
TREAD_PERIOD = 8                # native px between cleats (3*8=24 % 8 == 0 -> seamless)
NOTCH_W = 3

WALK_FRAMES, IDLE_FRAMES, SHOOT_FRAMES, HIT_FRAMES = 8, 4, 5, 4


def _tread_notches(img: Image.Image, phase: int) -> None:
    """Dark cleats scrolling rearward along the bottom track band (seamless loop)."""
    a = np.asarray(img).astype(np.float32)
    y0, y1 = TREAD_ROWS
    xs = np.arange(img.width)
    notch = ((xs + phase) % TREAD_PERIOD) < NOTCH_W
    band = a[y0:y1]
    band[..., :3] *= np.where(notch[None, :], 0.62, 1.0)[..., None]
    img.paste(Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)))


def _idle_puffs(img: Image.Image, k: int) -> None:
    """Exhaust smoke over the rear deck, at the base of the baked plume (seamless)."""
    ex, ey = 20.0, 44.0
    n = IDLE_FRAMES
    ov = Image.new("RGBA", img.size, (100, 96, 90, 0))  # constant RGB -> no fringe
    d = ImageDraw.Draw(ov)
    for p in (k, (k + 1) % n):
        t = p / float(n)
        px, py = ex - 1.9 * t, ey - (1.3 + 7.0 * t)
        r = 1.4 + 3.5 * t
        aa = int((0.72 * (1.0 - t) ** 1.3 + 0.08) * 255)
        d.ellipse([px - r, py - r, px + r, py + r], fill=(96, 92, 86, aa))
        hr = r * 0.55
        d.ellipse([px - hr - r * 0.15, py - hr - r * 0.2,
                   px + hr - r * 0.15, py + hr - r * 0.2],
                  fill=(134, 130, 122, int(aa * 0.7)))
    img.alpha_composite(ov)


def _muzzle_burst(img: Image.Image, k: int) -> None:
    """Gun blast + drifting smoke at the barrel socket (native coords, post-hue)."""
    sx, sy = SOCKET
    ox, oy = -1.6 * k, -2.0 * k          # smoke drifts up and rearward
    d = ImageDraw.Draw(img)
    if k <= 1:
        t = float(k)
        r = 10.1 - 3.8 * t               # flash shrinks fast
        a = int(235 - 100 * t)
        pts = []
        for i in range(16):
            ang = math.pi * 2.0 * i / 16.0
            rr = r if i % 2 == 0 else r * 0.42
            pts.append((sx + math.cos(ang) * rr, sy + math.sin(ang) * rr * 0.9))
        d.polygon(pts, fill=(255, 172, 56, a))
        d.ellipse([sx - r * 0.6, sy - r * 0.6, sx + r * 0.6, sy + r * 0.6],
                  fill=(255, 236, 152, min(255, a + 20)))
        d.ellipse([sx - r * 0.28, sy - r * 0.28, sx + r * 0.28, sy + r * 0.28],
                  fill=(255, 255, 244, 255))
    if k >= 1:
        smoke_a = (0, 168, 105, 60, 26)[k]
        smoke_r = (0.0, 3.5, 4.8, 6.1, 7.1)[k]
        cx, cy = sx + ox, sy + oy
        d.ellipse([cx - smoke_r, cy - smoke_r, cx + smoke_r, cy + smoke_r],
                  fill=(122, 118, 112, smoke_a))
        hr = smoke_r * 0.55
        d.ellipse([cx - hr - 0.6, cy - hr - 0.9, cx + hr - 0.6, cy + hr - 0.9],
                  fill=(158, 154, 147, int(smoke_a * 0.75)))


def make_barrel() -> None:
    """Static hull + rotating barrel sprite (game size, hue-shifted)."""
    barrel = Image.open(SRC_BARREL).convert("RGBA")
    bw = max(4, int(round(barrel.width * K)))
    bh = max(3, int(round(barrel.height * K)))
    gb = barrel.resize((bw, bh), Image.LANCZOS)
    _hue_shift(gb, HUE).save(os.path.join(OUT, "barrel_%s.png" % KEY))
    print("barrel_%s.png %dx%d  (BARREL_LEN=%d)" % (KEY, bw, bh, bw))
    hull = Image.open(SRC_HULL).convert("RGBA").resize((GAME_W, GAME_H), Image.LANCZOS)
    _hue_shift(hull, HUE).save(os.path.join(OUT, "tank_%s.png" % KEY))
    print("tank_%s.png %dx%d" % (KEY, GAME_W, GAME_H))


def make_animations() -> None:
    """Bake walk (tread scroll + spinning hubs), idle (exhaust), shoot and hit strips."""
    hull = Image.open(SRC_HULL).convert("RGBA")
    for k in range(WALK_FRAMES):
        f = hull.copy()
        for cx, cy in WHEELS:
            _rotate_wheel(f, cx, cy, WHEEL_R, -45.0 * k)   # clockwise = rolling right
        _tread_notches(f, 3 * k)                           # shifts left -> rearward
        g = f.resize((GAME_W, GAME_H), Image.LANCZOS)
        _hue_shift(g, HUE).save(os.path.join(OUT, "walk_%s_%d.png" % (KEY, k)))
    for k in range(IDLE_FRAMES):
        g = _hue_shift(hull.resize((GAME_W, GAME_H), Image.LANCZOS), HUE)
        puff = Image.new("RGBA", hull.size, (100, 96, 90, 0))
        _idle_puffs(puff, k)
        g.alpha_composite(puff.resize((GAME_W, GAME_H), Image.LANCZOS))
        g.save(os.path.join(OUT, "idle_%s_%d.png" % (KEY, k)))
    for k in range(SHOOT_FRAMES):
        g = _hue_shift(hull.resize((GAME_W, GAME_H), Image.LANCZOS), HUE)
        burst = Image.new("RGBA", hull.size, (150, 140, 120, 0))
        _muzzle_burst(burst, k)
        g.alpha_composite(burst.resize((GAME_W, GAME_H), Image.LANCZOS))
        g.save(os.path.join(OUT, "shoot_%s_%d.png" % (KEY, k)))
    for k in range(HIT_FRAMES):
        g = _hue_shift(hull.resize((GAME_W, GAME_H), Image.LANCZOS), HUE)
        _hit_flash(g, k)
        g.save(os.path.join(OUT, "hit_%s_%d.png" % (KEY, k)))
    print("animations: %d walk + %d idle + %d shoot + %d hit" % (
        WALK_FRAMES, IDLE_FRAMES, SHOOT_FRAMES, HIT_FRAMES))


if __name__ == "__main__":
    make_barrel()
    make_animations()
    print("v5 assets done.  PIVOT_OFF=(%.2f, %.2f)  BARREL_LEN=%d" % (
        (SOCKET[0] - 65.0) * K, (SOCKET[1] - 49.5) * K,
        max(4, int(round(49 * K)))))
