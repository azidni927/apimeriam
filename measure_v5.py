"""Measure the v5 hull: wheel hubs, tread band rows.

Socket position is already known from split_v5.py: (97, 36) in src2_hull.png.
Run: python measure_v5.py
"""
import os
import numpy as np
import cv2
from PIL import Image, ImageDraw

OUT = r"D:\temp\opencode\v5"
HULL = os.path.join(os.path.dirname(os.path.abspath(__file__)), "assets", "src2_hull.png")


def main():
    hull = Image.open(HULL).convert("RGBA")
    a = np.asarray(hull).astype(int)
    print("hull", hull.size, " socket=(97, 36)")

    # ---- road-wheel hubs: yellow blobs in lower half
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    yellow = (r > 125) & (g > 105) & (b < 125) & (np.abs(r - g) < 80)
    yellow[:55] = False          # lower half only
    n, lab, stats, cent = cv2.connectedComponentsWithStats(yellow.astype(np.uint8), 8)
    print("wheel candidates (area>=80, y>55):")
    for i in range(1, n):
        if stats[i, cv2.CC_STAT_AREA] >= 80:
            cx, cy = cent[i]
            print("   center (%.1f, %.1f) area %d bbox %d,%d %dx%d" % (
                cx, cy, stats[i, cv2.CC_STAT_AREA],
                stats[i, cv2.CC_STAT_LEFT], stats[i, cv2.CC_STAT_TOP],
                stats[i, cv2.CC_STAT_WIDTH], stats[i, cv2.CC_STAT_HEIGHT]))

    # ---- tread band: rows where track-chain gray spans wide x
    v = a[..., :3].max(axis=-1)
    sat = a[..., :3].max(axis=-1) - a[..., :3].min(axis=-1)
    alpha = a[..., 3] > 0
    chain = (sat < 45) & (v > 55) & (v < 165) & alpha
    print("chain rows (>=25 px):")
    rows = [y for y in range(55, hull.height) if int(chain[y].sum()) >= 25]
    print("  ", rows[0] if rows else None, "..", rows[-1] if rows else None)

    # ---- grid overlay of the track region
    crop = hull.crop((0, 55, hull.width, hull.height))
    s = 5
    big = crop.resize((crop.width * s, crop.height * s), Image.NEAREST)
    bg = Image.new("RGBA", big.size, (70, 70, 70, 255))
    big = Image.alpha_composite(bg, big)
    d = ImageDraw.Draw(big)
    for gy in range(0, crop.height, 5):
        d.line([(0, gy * s), (big.width, gy * s)], fill=(0, 255, 255))
        d.text((2, gy * s + 2), str(55 + gy), fill=(0, 255, 255))
    for gx in range(0, crop.width, 10):
        d.line([(gx * s, 0), (gx * s, big.height)], fill=(255, 0, 255))
        d.text((gx * s + 2, 2), str(gx), fill=(255, 0, 255))
    big.convert("RGB").save(os.path.join(OUT, "grid_track.png"))
    print("saved grid_track.png")


if __name__ == "__main__":
    main()
