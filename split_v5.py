"""Stage 2: split barrel from hull on the extracted tank, measure components.

Reads the segmentation from extract_v5 (frame 350, tank faces right),
cuts the barrel at the mantlet (x=97 native tank-local), straightens it,
and saves:
  assets/src2_hull.png     hull without barrel (native res, alpha)
  assets/src2_barrel.png   barrel straightened, base edge at left, centered
  D:/temp/opencode/v5/grid_hull.png   measurement grid (wheels/treads/exhaust)
  D:/temp/opencode/v5/grid_barrel.png
Prints: hull size, socket, barrel size, wheel centers, tread band, exhaust.
"""
import os
import sys
import numpy as np
import cv2
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from extract_v5 import grab, outline_mask, enclosed_region, largest_component, fill_holes

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "assets")
DBG = r"D:\temp\opencode\v5"
FRAME = 350
CUT_X = 97       # mantlet: barrel pixels are x >= CUT_X and y <= 47
BARREL_YMAX = 47


def extract_mask():
    fr = grab(FRAME)
    sub = fr[330:620, 860:1200].copy()
    ol = outline_mask(sub, 2, 3)
    enc = enclosed_region(sub, ol)
    enc = largest_component(enc)
    enc = fill_holes(enc)
    return cv2.cvtColor(sub, cv2.COLOR_BGR2RGB), enc


def grid_save(img, path, step=10, scale=4):
    im = Image.fromarray(img)
    big = im.resize((im.width * scale, im.height * scale), Image.NEAREST)
    d = ImageDraw.Draw(big)
    for gx in range(0, im.width, step):
        d.line([(gx * scale, 0), (gx * scale, big.height)], fill=(255, 0, 255))
        d.text((gx * scale + 2, 2), str(gx), fill=(255, 0, 255))
    for gy in range(0, im.height, step):
        d.line([(0, gy * scale), (big.width, gy * scale)], fill=(0, 255, 255))
        d.text((2, gy * scale + 2), str(gy), fill=(0, 255, 255))
    big.save(path)


def straighten_barrel(barrel):
    """Rotate until the axis is horizontal, trim, center the base edge."""
    img = Image.fromarray(barrel)
    for _ in range(6):
        a = np.asarray(img)
        m = a[..., 3] > 60
        ys, xs = np.nonzero(m)
        if xs.size < 50:
            break
        x0, x1 = int(xs.min()), int(xs.max())
        col = ys[xs == x0]
        if col.size < 2:
            col = ys[xs <= x0 + 2]
        yb = float(col.mean())
        mcol = ys[xs >= x1 - 2]
        ym = float(mcol.mean())
        if abs(ym - yb) < 0.6:
            break
        ang = np.degrees(np.arctan2(ym - yb, x1 - x0))
        img = img.rotate(ang, resample=Image.BICUBIC, expand=True, fillcolor=(0, 0, 0, 0))
        a = np.asarray(img)
        m = a[..., 3] > 60
        ys, xs = np.nonzero(m)
        img = img.crop((int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1))
    # center base edge vertically: pivot must sit at (0, h/2)
    a = np.asarray(img)
    m = a[..., 3] > 60
    ys, xs = np.nonzero(m)
    x0 = int(xs.min())
    col = ys[xs == x0]
    if col.size < 2:
        col = ys[xs <= x0 + 2]
    base_y = float(col.mean())
    h = img.height
    extra = int(round(h - 2.0 * base_y))
    if extra > 0:
        canvas = Image.new("RGBA", (img.width, h + extra), (0, 0, 0, 0))
        canvas.paste(img, (0, extra))
        img = canvas
    elif extra < 0:
        canvas = Image.new("RGBA", (img.width, h - extra), (0, 0, 0, 0))
        canvas.paste(img, (0, 0))
        img = canvas
    return img


def main():
    rgb, mask = extract_mask()
    ys, xs = np.nonzero(mask)
    tx0, ty0 = int(xs.min()), int(ys.min())
    print("tank bbox in window: x %d-%d y %d-%d" % (tx0, int(xs.max()), ty0, int(ys.max())))

    # tank-local coordinates (crop window to the tank bbox, like the grid)
    tx1, ty1 = int(xs.max()), int(ys.max())
    rgb_t = rgb[ty0:ty1 + 1, tx0:tx1 + 1]
    local = mask[ty0:ty1 + 1, tx0:tx1 + 1]
    H, W = local.shape
    yy, xx = np.mgrid[0:H, 0:W]

    barrel_m = local & (xx >= CUT_X) & (yy <= BARREL_YMAX)
    hull_m = local & ~barrel_m
    rgb = rgb_t  # crop() below works in tank-local coords now

    def crop(m):
        ys2, xs2 = np.nonzero(m)
        x0, y0, x1, y1 = xs2.min(), ys2.min(), xs2.max(), ys2.max()
        a = rgb.copy()
        alpha = np.where(m, 255, 0).astype(np.uint8)
        out = np.dstack([a, alpha])[y0:y1 + 1, x0:x1 + 1]
        return Image.fromarray(out), (int(x0), int(y0), int(x1), int(y1))

    hull_img, hull_box = crop(hull_m)
    print("hull box", hull_box, "size", hull_img.size)
    barrel_img_raw, barrel_box = crop(barrel_m)
    print("barrel box", barrel_box, "size", barrel_img_raw.size)

    barrel_img = straighten_barrel(np.asarray(barrel_img_raw))
    if not isinstance(barrel_img, Image.Image):
        barrel_img = Image.fromarray(barrel_img)
    print("barrel straightened", barrel_img.size)

    hull_img.save(os.path.join(OUT, "src2_hull.png"))
    barrel_img.save(os.path.join(OUT, "src2_barrel.png"))

    # socket = cut point in hull-crop coords
    socket = (CUT_X - hull_box[0], 36 - hull_box[1])
    print("socket in hull crop:", socket)

    # measurement grids
    grid_save(np.asarray(hull_img.convert("RGB")), os.path.join(DBG, "grid_hull.png"))
    b = barrel_img if isinstance(barrel_img, Image.Image) else Image.fromarray(barrel_img)
    bg = Image.new("RGBA", b.size, (70, 70, 70, 255))
    comp = np.asarray(Image.alpha_composite(bg, b).convert("RGB"))
    grid_save(comp, os.path.join(DBG, "grid_barrel.png"), step=5, scale=6)

    # rough auto-measure of yellow wheel hubs (for verification only)
    a = np.asarray(hull_img.convert("RGB")).astype(int)
    r, g, bl = a[..., 0], a[..., 1], a[..., 2]
    yellow = (r > 140) & (g > 120) & (bl < 110) & (np.abs(r - g) < 70)
    n, lab, stats, cent = cv2.connectedComponentsWithStats(yellow.astype(np.uint8), 8)
    print("yellow blobs (wheel hubs?), area>=40:")
    for i in range(1, n):
        if stats[i, cv2.CC_STAT_AREA] >= 40:
            print("   center (%.0f, %.0f) area %d  bbox %d,%d %dx%d" % (
                cent[i][0], cent[i][1], stats[i, cv2.CC_STAT_AREA],
                stats[i, cv2.CC_STAT_LEFT], stats[i, cv2.CC_STAT_TOP],
                stats[i, cv2.CC_STAT_WIDTH], stats[i, cv2.CC_STAT_HEIGHT]))


if __name__ == "__main__":
    main()
