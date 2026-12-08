"""Build the three extra tank types (bronze, violet, teal) from art_src/*.png.

    python make_new_tanks.py      (run from the project root, then: python gen_scenes.py)

art_src/<key>_body_hi.png is the hull + turret cut out of the reference footage:
facing RIGHT, NO barrel, turret front flattened.  This script
  * scales it to the game size (72 px wide),
  * writes idle(4) / walk(8) / shoot(5) / hit(4) frames  -> assets/<anim>_<key>_N.png
      - walk/idle/shoot bobbing and recoil come from tank.gd (_anim_off), so those
        frames share one image; hit frames flash white exactly like the old tanks
  * draws a STRAIGHT barrel whose left-centre pixel is the pivot, hidden inside the
    turret (same rule as fix_tank_art.py)   -> assets/barrel_<key>.png
  * bakes the menu preview with the barrel level and pointing forward
                                            -> assets/preview_tank_<key>.png
and prints the geometry rows for gen_scenes.py.
"""
import importlib.util
import os

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.join(HERE, "assets")
SRC = os.path.join(HERE, "art_src")

spec = importlib.util.spec_from_file_location("fx", os.path.join(HERE, "fix_tank_art.py"))
fx = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fx)

GOLD = [(255, 214, 96), (232, 172, 52), (176, 118, 36)]
BODY_W = 72
HIT_MIX = [0.89, 0.5, 0.22, 0.0]          # same white mix as the original hit frames

# pivot_y: barrel height inside the turret (px from the top of the frame);
# back: how many px behind the turret's front face the pivot sits (hidden base)
TANKS = {
    "bronze": dict(scene="tank_bronze", root="TankBronze", name="Bronze Fang", style="single",
                   pivot_y=10, back=6,
                   ramp=[(236, 176, 70), (205, 140, 52), (165, 104, 40), (120, 74, 34), (84, 52, 30)],
                   top=(26, 30, 74), bot=(16, 18, 50), ring=(120, 74, 34), gold=True),
    "violet": dict(scene="tank_violet", root="TankViolet", name="Violet Titan", style="bundle",
                   pivot_y=9, back=7),
    "teal": dict(scene="tank_teal", root="TankTeal", name="Teal Hover", style="single",
                 pivot_y=7, back=6,
                 ramp=[(128, 222, 205), (76, 176, 168), (44, 130, 132), (30, 94, 104), (20, 64, 76)],
                 top=(14, 34, 52), bot=(10, 20, 34), ring=(30, 94, 104), gold=True),
}
LENGTH = 34


def _ramp(r, i, n):
    if n <= 1:
        return r[len(r) // 2]
    return r[int(round(i / (n - 1) * (len(r) - 1)))]


def make_single(s):
    w, h = LENGTH, 11                      # axis through row 5
    tube, collar, muzzle = 3, 5, 4
    cx, bx, mx = (7, 10), (17, 22), (w - 6, w - 1)
    im = np.zeros((h, w, 4), np.uint8)
    for x in range(w):
        in_collar = cx[0] <= x <= cx[1]
        in_muzzle = mx[0] <= x <= mx[1]
        hh = collar if in_collar else muzzle if in_muzzle else tube
        rows = list(range(5 - hh, 5 + hh + 1))
        fill = rows[1:-1]
        im[rows[0], x] = (*s["top"], 255)
        im[rows[-1], x] = (*s["bot"], 255)
        for i, r in enumerate(fill):
            col = _ramp(GOLD, i, len(fill)) if (s["gold"] and (in_collar or in_muzzle)) \
                else _ramp(s["ramp"], i, len(fill))
            im[r, x] = (*col, 255)
        if x in (cx[0], cx[1], bx[0], bx[1], mx[0]):
            for r in fill:
                im[r, x] = (*s["ring"], 255)
        if x in (mx[0] + 2, mx[0] + 4):
            for r in fill:
                im[r, x] = (*s["bot"], 255)
    return Image.fromarray(im, "RGBA")


def make_bundle(_s):
    w, h = LENGTH, 13                      # three tubes, axis through row 6
    OUT, DIV = (24, 20, 60), (40, 24, 70)
    tube = [(176, 128, 230), (124, 74, 178), (84, 46, 128)]
    im = np.zeros((h, w, 4), np.uint8)

    def put(y, x, c):
        im[y, x] = (*c, 255)
    for x in range(w):
        put(0, x, OUT); put(12, x, OUT); put(4, x, DIV); put(8, x, DIV)
        for r0 in (1, 5, 9):
            for k in range(3):
                put(r0 + k, x, tube[k])
        band = 7 <= x <= 9 or 19 <= x <= 20 or x >= w - 5
        if band:
            for y in range(1, 12):
                if y in (4, 8):
                    put(y, x, (110, 70, 30) if x < w - 5 else DIV)
                else:
                    put(y, x, GOLD[0] if y in (1, 5, 9) else GOLD[1] if y in (2, 6, 10) else GOLD[2])
            if x == w - 3:
                for y in (1, 2, 3, 5, 6, 7, 9, 10, 11):
                    put(y, x, (40, 24, 50))
    return Image.fromarray(im, "RGBA")


def scale_body(key):
    hi = Image.open(os.path.join(SRC, "%s_body_hi.png" % key)).convert("RGBA")
    h = int(round(hi.height * BODY_W / hi.width))
    a = np.array(hi).astype(float)
    al = a[..., 3:4] / 255.0
    rgb = Image.fromarray((a[..., :3] * al).round().astype(np.uint8), "RGB").resize((BODY_W, h), Image.LANCZOS)
    alp = Image.fromarray(a[..., 3].astype(np.uint8), "L").resize((BODY_W, h), Image.LANCZOS)
    r = np.array(rgb).astype(float)
    A = np.array(alp).astype(float) / 255.0
    out = np.zeros((h, BODY_W, 4), np.uint8)
    out[..., :3] = np.clip(r / np.maximum(A[..., None], 1e-3), 0, 255).round().astype(np.uint8)
    out[..., 3] = np.where(A > 0.35, np.clip(A * 1.4, 0, 1) * 255, 0).astype(np.uint8)
    return out


def write_frames(key, base):
    img = Image.fromarray(base, "RGBA")
    for anim, n in (("idle", 4), ("walk", 8), ("shoot", 5)):
        for i in range(n):
            img.save(os.path.join(ASSETS, "%s_%s_%d.png" % (anim, key, i)))
    for i, k in enumerate(HIT_MIX):
        fr = base.copy().astype(float)
        m = fr[..., 3] > 0
        fr[..., :3][m] = fr[..., :3][m] + (255.0 - fr[..., :3][m]) * k
        Image.fromarray(np.clip(fr, 0, 255).round().astype(np.uint8), "RGBA").save(
            os.path.join(ASSETS, "hit_%s_%d.png" % (key, i)))


def main():
    rows = []
    for key, s in TANKS.items():
        base = scale_body(key)
        h, w = base.shape[:2]
        write_frames(key, base)
        al = base[..., 3] > 128
        dist = ndi.distance_transform_edt(al)
        front = max(x for x in range(w) if al[s["pivot_y"], x])
        xp, yp = front - s["back"], s["pivot_y"]
        pivot = (round(xp + 0.5 - w / 2.0, 1), round(yp + 0.5 - h / 2.0, 1))
        barrel = make_single(s) if s["style"] == "single" else make_bundle(s)
        barrel.save(os.path.join(ASSETS, "barrel_%s.png" % key))
        fx.GEOM[key] = dict(body=(w, h), pivot=pivot, length=LENGTH, facing=1, angle=0.0, clean_x=0)
        size = fx.bake_preview(key)
        half = barrel.height / 2.0
        print("%-7s body %dx%d  front x=%d  pivot px=(%d,%d) off=%s  clearance %.1f (barrel half-thickness %.1f)  preview %s"
              % (key, w, h, front, xp, yp, pivot, dist[yp, xp], half, size))
        rows.append('    ("%s", "%s", "%s", "%s", 0, 120, 1, 0.0,\n     %.1f, %.1f, (%g, %g), %.1f),'
                    % (key, s["scene"], s["root"], s["name"], float(w), float(h), pivot[0], pivot[1], float(LENGTH)))
    print("\n# rows for gen_scenes.TEAMS:")
    print("\n".join(rows))


if __name__ == "__main__":
    main()
