"""Fix the tank barrel art (run from the project root:  python fix_tank_art.py).

What it does
  1. barrel_<key>.png  - regenerates STRAIGHT barrels.  The texture's left-centre
     pixel is the rotation pivot (this is what tank.gd / tools/barrel_check.gd
     expect).  The pivot now sits INSIDE the turret and the first few pixels of
     the barrel are hidden under the hull (Barrel is drawn below Body), so the
     barrel visibly emerges from the turret at every angle instead of swinging
     around a point in mid-air.
  2. shoot_<key>_N.png - the old shoot frames had a muzzle flash / smoke baked
     in at one fixed spot (wrong whenever the barrel is not at that angle; the
     game already draws its own flash at the real barrel tip).  The front part of
     the turret is restored from idle_0 so only the real hull remains.
  3. preview_tank_<key>.png - the menu picker art (hull + barrel at the scene's
     start angle), rebaked with the new barrels and the forward-facing start.

Keep GEOM in sync with gen_scenes.py (pivot_off / barrel_len / start angle).
"""
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.join(HERE, "assets")

# key -> body frame size, pivot_off (vs hull centre, facing right), barrel_len,
# facing used by the scene, and the start angle shown in the menu / on spawn.
GEOM = {
    "player": dict(body=(72, 37), pivot=(10.5, -8.0), length=34, facing=1, angle=0.0, clean_x=44),
    "enemy": dict(body=(72, 37), pivot=(10.5, -8.0), length=34, facing=-1, angle=0.0, clean_x=44),
    "enemy2": dict(body=(72, 37), pivot=(10.5, -8.0), length=34, facing=-1, angle=0.0, clean_x=44),
    "enemy3": dict(body=(72, 55), pivot=(11.5, -8.31), length=33, facing=-1, angle=0.0, clean_x=50),
}

# colour ramps, highlight -> shade (taken from the original barrel textures)
RAMPS = {
    "player": dict(ramp=[(120, 240, 96), (96, 192, 48), (72, 144, 48), (48, 96, 24), (48, 72, 24)],
                   top=(48, 72, 24), bot=(24, 24, 24), ring=(48, 96, 24)),
    "enemy": dict(ramp=[(240, 144, 96), (216, 120, 72), (144, 72, 48), (120, 24, 24), (72, 24, 24)],
                  top=(72, 24, 24), bot=(24, 24, 24), ring=(120, 24, 24)),
    "enemy2": dict(ramp=[(96, 144, 240), (72, 120, 216), (48, 96, 192), (24, 72, 120), (24, 48, 72)],
                   top=(24, 48, 72), bot=(24, 24, 24), ring=(24, 72, 120)),
    "enemy3": dict(ramp=[(112, 120, 240), (72, 72, 200), (48, 48, 160), (24, 32, 120), (16, 24, 80)],
                   top=(88, 104, 48), bot=(32, 48, 16), ring=(16, 24, 80)),
}


def _ramp_color(ramp, idx, n):
    """Pick a ramp colour for fill row idx of n (0 = top)."""
    if n <= 1:
        return ramp[len(ramp) // 2]
    t = idx / (n - 1)
    return ramp[int(round(t * (len(ramp) - 1)))]


def make_barrel(key):
    g = GEOM[key]
    pal = RAMPS[key]
    w = g["length"]
    big = key == "enemy3"
    h = 16 if big else 11
    # half-thickness (rows above/below the axis) per section
    if big:                                   # even height: axis between rows 7|8
        tube, collar, bulge, muzzle = 5, 7, 5, 6
        collar_x, bulge_x, muzzle_x = (11, 15), (21, 26), (w - 5, w - 1)
    else:                                     # odd height: axis through row 5
        tube, collar, bulge, muzzle = 3, 5, 3, 4
        collar_x, bulge_x, muzzle_x = (7, 10), (17, 22), (w - 6, w - 1)
    im = np.zeros((h, w, 4), np.uint8)

    def rows_for(hh):
        if big:
            return list(range(8 - hh, 8 + hh))
        return list(range(5 - hh, 5 + hh + 1))

    for x in range(w):
        hh = tube
        if collar_x[0] <= x <= collar_x[1]:
            hh = collar
        elif bulge_x[0] <= x <= bulge_x[1]:
            hh = bulge
        elif muzzle_x[0] <= x <= muzzle_x[1]:
            hh = muzzle
        rows = rows_for(hh)
        fill = rows[1:-1]
        im[rows[0], x] = (*pal["top"], 255)
        im[rows[-1], x] = (*pal["bot"], 255)
        for i, r in enumerate(fill):
            im[r, x] = (*_ramp_color(pal["ramp"], i, len(fill)), 255)
        # ring edges: darker first / last column of the thick sections
        if x in (collar_x[0], collar_x[1], bulge_x[0], bulge_x[1], muzzle_x[0]):
            for r in fill:
                im[r, x] = (*pal["ring"], 255)
        # muzzle brake slits
        if x in (muzzle_x[0] + 2, muzzle_x[0] + 4) and muzzle_x[1] - muzzle_x[0] >= 4:
            for r in fill:
                im[r, x] = (*pal["bot"], 255)
    return Image.fromarray(im, "RGBA")


# --------------------------------------------------------------------------
# compositor that mimics tank.gd (Barrel drawn under Body, nearest filtering)
# --------------------------------------------------------------------------
def _stamp_barrel(canvas, tex, pivot, angle_deg, ox, oy):
    """Draw tex rotated about its left-centre onto canvas (facing right)."""
    th, tw = tex.shape[:2]
    a = np.deg2rad(angle_deg)
    c, s = np.cos(a), np.sin(a)
    H, W = canvas.shape[:2]
    ys, xs = np.mgrid[0:H, 0:W]
    dx = xs + 0.5 - (ox + pivot[0])
    dy = ys + 0.5 - (oy + pivot[1])
    # inverse of "rotate by -angle" (screen y is down): u along barrel, v across
    u = dx * c - dy * s
    v = dx * s + dy * c
    sx = np.floor(u).astype(int)
    sy = np.floor(v + th * 0.5).astype(int)
    ok = (sx >= 0) & (sx < tw) & (sy >= 0) & (sy < th)
    px = np.zeros((H, W, 4), np.uint8)
    px[ok] = tex[sy[ok], sx[ok]]
    return _over(canvas, px)


def _over(dst, src):
    a = src[..., 3:4].astype(float) / 255.0
    out = dst.astype(float)
    out[..., :3] = src[..., :3] * a + dst[..., :3] * (1 - a)
    out[..., 3:4] = np.maximum(dst[..., 3:4], src[..., 3:4])
    return out.round().astype(np.uint8)


def compose(key, angle, facing=1, anim="idle", frame=0, dxy=(0, 0), size=(220, 160), barrel=None,
            body_dir=None, pivot=None):
    """Return an RGBA array: tank at the canvas centre (origin = hull centre)."""
    g = GEOM[key]
    W, H = size
    ox, oy = W // 2, H // 2 + 8
    canvas = np.zeros((H, W, 4), np.uint8)
    off = (dxy[0], dxy[1])
    pv = pivot or g["pivot"]
    btex = np.array(barrel if barrel is not None else
                    Image.open(os.path.join(ASSETS, "barrel_%s.png" % key)).convert("RGBA"))
    p = (pv[0] + off[0], pv[1] + off[1])
    canvas = _stamp_barrel(canvas, btex, p, angle, ox, oy)
    bw, bh = g["body"]
    bdir = body_dir or ASSETS
    body = np.array(Image.open(os.path.join(bdir, "%s_%s_%d.png" % (anim, key, frame))).convert("RGBA"))
    top = oy + off[1] - bh // 2
    left = ox + off[0] - bw // 2
    layer = np.zeros_like(canvas)
    layer[top:top + bh, left:left + bw] = body
    canvas = _over(canvas, layer)
    if facing == -1:
        canvas = canvas[:, ::-1].copy()
        # the canvas is symmetric around the origin column only if W is even
    return canvas


# --------------------------------------------------------------------------
def clean_shoot_frames(key):
    g = GEOM[key]
    x0 = g["clean_x"]
    ref = np.array(Image.open(os.path.join(ASSETS, "idle_%s_0.png" % key)).convert("RGBA"))
    for i in range(5):
        p = os.path.join(ASSETS, "shoot_%s_%d.png" % (key, i))
        fr = np.array(Image.open(p).convert("RGBA"))
        fr[:, x0:] = ref[:, x0:]
        Image.fromarray(fr, "RGBA").save(p)


def bake_preview(key):
    """Same composition tools/tank_previews.gd bakes: idle frame 1, no labels."""
    g = GEOM[key]
    arr = compose(key, g["angle"], 1, "idle", 1, dxy=(0, 1), size=(160, 140))   # menu cards: always face right
    ys, xs = np.nonzero(arr[..., 3] > 0)
    arr = arr[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    Image.fromarray(arr, "RGBA").save(os.path.join(ASSETS, "preview_tank_%s.png" % key))
    return arr.shape[1], arr.shape[0]


def main():
    for key in GEOM:
        make_barrel(key).save(os.path.join(ASSETS, "barrel_%s.png" % key))
        clean_shoot_frames(key)
        print("barrel + shoot frames:", key)
    for key in GEOM:
        print("preview", key, bake_preview(key))


if __name__ == "__main__":
    sys.exit(main())
