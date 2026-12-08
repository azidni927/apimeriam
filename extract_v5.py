"""Extract the new cartoon tank from the source video (v5 source art).

Strategy: the tank is enclosed by a thick dark-navy cartoon outline.
1. grab a clean frame, locate the tank
2. detect dark outline pixels -> close gaps -> flood fill background from the
   border -> whatever is enclosed = tank (+ HUD box, kept separate by the gap)
3. fill interior holes, cut the barrel off along the mantlet
4. straighten the barrel, flip hull to face right
Outputs preview images to D:/temp/opencode/v5/ for visual verification.
"""
import os
import numpy as np
import cv2
from PIL import Image, ImageDraw

V = r"C:\Users\SUPER\Videos\Captures\TANKOMA BATTLE by mikemikegunsou - Google Chrome 2026-11-20 00-29-25.mp4"
DBG = r"D:\temp\opencode\v5"
os.makedirs(DBG, exist_ok=True)

# candidate clean frames (no damage numbers / aim text over the tank)
FRAMES = [44, 150, 260, 350]


def grab(p):
    cap = cv2.VideoCapture(V)
    cap.set(cv2.CAP_PROP_POS_FRAMES, p)
    ok, fr = cap.read()
    cap.release()
    if not ok:
        raise RuntimeError("frame read failed %d" % p)
    return fr  # BGR


def tank_bbox(fr, x0, x1, y0, y1):
    """Locate the tank inside a search window via its dark outline."""
    sub = fr[y0:y1, x0:x1]
    hsv = cv2.cvtColor(sub, cv2.COLOR_BGR2HSV)
    v = hsv[..., 2].astype(int)
    b, g, r = sub[..., 0].astype(int), sub[..., 1].astype(int), sub[..., 2].astype(int)
    # dark navy outline: dark, blue >= red
    outline = (v < 95) & (b + 6 >= r)
    ys, xs = np.nonzero(outline)
    return xs.min(), xs.max(), ys.min(), ys.max(), outline


def outline_mask(sub, iters=2, ksize=3):
    """Binary mask of the tank's dark cartoon outline (closed)."""
    hsv = cv2.cvtColor(sub, cv2.COLOR_BGR2HSV)
    v = hsv[..., 2].astype(int)
    b, r = sub[..., 0].astype(int), sub[..., 2].astype(int)
    m = ((v < 95) & (b + 6 >= r)).astype(np.uint8)
    # close gaps in the outline, but keep thin interior lines too
    k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (ksize, ksize))
    m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, k, iterations=iters)
    return m


def enclosed_region(sub, outline):
    """Flood background from the border through non-outline pixels."""
    bg = (outline == 0).astype(np.uint8)
    h, w = bg.shape
    ff = bg.copy()
    mask = np.zeros((h + 2, w + 2), np.uint8)
    # NOTE: with FLOODFILL_MASK_ONLY the fill value comes from (flags >> 8) & 0xff
    flags = 4 | cv2.FLOODFILL_MASK_ONLY | (255 << 8)
    # seeds: all border pixels that are not outline
    seeds = []
    seeds += [(0, x) for x in range(w) if bg[0, x]]
    seeds += [(h - 1, x) for x in range(w) if bg[h - 1, x]]
    seeds += [(y, 0) for y in range(h) if bg[y, 0]]
    seeds += [(y, w - 1) for y in range(h) if bg[y, w - 1]]
    for sy, sx in seeds:
        if ff[sy, sx]:
            cv2.floodFill(ff, mask, (sx, sy), 0, None, None, flags)
    interior = (mask[1:-1, 1:-1] == 0)   # not reached from border = enclosed
    return interior


def fill_holes(m):
    """Fill holes inside a boolean mask."""
    inv = (~m).astype(np.uint8)
    h, w = inv.shape
    ff = inv.copy()
    mask = np.zeros((h + 2, w + 2), np.uint8)
    flags = 4 | cv2.FLOODFILL_MASK_ONLY | (255 << 8)
    for x in range(w):
        if ff[0, x]:
            cv2.floodFill(ff, mask, (x, 0), 0, None, None, flags)
        if ff[h - 1, x]:
            cv2.floodFill(ff, mask, (x, h - 1), 0, None, None, flags)
    for y in range(h):
        if ff[y, 0]:
            cv2.floodFill(ff, mask, (0, y), 0, None, None, flags)
        if ff[y, w - 1]:
            cv2.floodFill(ff, mask, (w - 1, y), 0, None, None, flags)
    outside = mask[1:-1, 1:-1] > 0
    return m | ~outside


def largest_component(m):
    n, lab, stats, _ = cv2.connectedComponentsWithStats(m.astype(np.uint8), 8)
    if n <= 1:
        return m
    idx = 1 + np.argmax(stats[1:, cv2.CC_STAT_AREA])
    return lab == idx


def main():
    for p in FRAMES:
        fr = grab(p)
        # search window around the right tank (from the contact sheet)
        x0, x1, y0, y1 = 860, 1200, 330, 620
        sub = fr[y0:y1, x0:x1].copy()
        # adaptively close the outline until the enclosed blob looks like a
        # tank (a ~140x100 silhouette is 7000+ px); weak closing leaks the
        # flood into the hull through 1px antialias gaps in the barrel edge
        best = None
        for iters, ksize in [(2, 3), (3, 3), (3, 5), (4, 5), (5, 7)]:
            ol = outline_mask(sub, iters, ksize)
            enc = enclosed_region(sub, ol)
            enc = largest_component(enc)
            area = int(enc.sum())
            if best is None or area > best[0]:
                best = (area, enc.copy())
            if area >= 7000:
                break
        enc = fill_holes(best[1])
        ys, xs = np.nonzero(enc)
        print("f%d  bbox x %d-%d y %d-%d  (%dx%d)  area=%d" % (
            p, xs.min(), xs.max(), ys.min(), ys.max(),
            xs.max() - xs.min() + 1, ys.max() - ys.min() + 1, enc.sum()))
        # preview: mask + composite on gray
        rgb = cv2.cvtColor(sub, cv2.COLOR_BGR2RGB)
        out = rgb.copy()
        out[enc] = (out[enc] * 0.45 + np.array([255, 80, 80]) * 0.55).astype(np.uint8)
        Image.fromarray(out).save(os.path.join(DBG, "seg_f%03d.png" % p))
        # alpha cutout on gray
        a = np.dstack([rgb, (enc * 255).astype(np.uint8)])
        bgc = np.full_like(rgb, 70)
        comp = np.where(enc[..., None], rgb, bgc)
        Image.fromarray(comp).save(os.path.join(DBG, "cut_f%03d.png" % p))
    print("saved previews to", DBG)


if __name__ == "__main__":
    main()
