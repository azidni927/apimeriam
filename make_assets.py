"""Generate high-quality pixel-art assets for Ironclad Skirmish (v3)."""
import os
import math
import random
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "assets")
os.makedirs(OUT, exist_ok=True)

FONT_IMPACT = "C:/Windows/Fonts/impact.ttf"
FONT_BOLD = "C:/Windows/Fonts/arialbd.ttf"

# Source art extracted from the reference sprite sheet (Sprite Smithy export)
SRC_HULL = os.path.join(OUT, "src_hull.png")       # 206x106 hull without barrel
SRC_BARREL = os.path.join(OUT, "src_barrel.png")   # barrel sprite (slightly tilted)

# Game sizes (must match tank.gd HULL_W/HULL_H)
GAME_W, GAME_H = 72, 37
SOCKET = (149.0, 20.5)  # barrel base position in native hull coords


def hsh(x, y=0):
    """Deterministic hash 0..1."""
    n = (x * 9301 + y * 49297 + 233280) % 233280
    return n / 233280.0


# ===================================================================== BATTLE BG
def make_battle_bg(w=1152, h=648):
    img = Image.new("RGBA", (w, h))
    d = ImageDraw.Draw(img)

    # --- rich sky gradient
    stops = [(0.0, (56, 126, 222)), (0.45, (110, 178, 238)),
             (0.75, (168, 216, 247)), (1.0, (214, 238, 251))]
    horizon = 445
    for y in range(horizon):
        t = y / horizon
        for i in range(len(stops) - 1):
            t0, c0 = stops[i]
            t1, c1 = stops[i + 1]
            if t0 <= t <= t1:
                k = (t - t0) / (t1 - t0)
                c = tuple(int(c0[j] + (c1[j] - c0[j]) * k) for j in range(3))
                break
        d.line([(0, y), (w, y)], fill=c + (255,))

    # --- clouds with shadowed undersides
    def cloud(cx, cy, s, seed):
        rnd = random.Random(seed)
        blobs = [(-46, 8, 15), (-30, -2, 20), (-8, -10, 24), (16, -6, 20),
                 (36, 4, 16), (52, 10, 12), (-58, 14, 10)]
        # shadow pass (bottom)
        for bx, by, r in blobs:
            x0, y0 = cx + (bx) * s - r * s, cy + (by + 6) * s - r * s
            x1, y1 = cx + (bx) * s + r * s, cy + (by + 6) * s + r * s
            d.ellipse([x0, y0, x1, y1], fill=(196, 216, 240, 235))
        # main pass
        for bx, by, r in blobs:
            x0, y0 = cx + bx * s - r * s, cy + by * s - r * s
            x1, y1 = cx + bx * s + r * s, cy + by * s + r * s
            d.ellipse([x0, y0, x1, y1], fill=(255, 255, 255, 245))
        # bright top
        for bx, by, r in blobs[:5]:
            x0, y0 = cx + bx * s - r * s * 0.7, cy + (by - 5) * s - r * s * 0.6
            x1, y1 = cx + bx * s + r * s * 0.7, cy + (by - 5) * s + r * s * 0.6
            d.ellipse([x0, y0, x1, y1], fill=(255, 255, 255, 255))
        d.rectangle([cx - 50 * s, cy + 6 * s, cx + 54 * s, cy + 15 * s],
                    fill=(196, 216, 240, 235))
        d.rectangle([cx - 50 * s, cy + 4 * s, cx + 54 * s, cy + 11 * s],
                    fill=(255, 255, 255, 245))

    cloud(150, 95, 1.5, 1)
    cloud(450, 58, 1.05, 2)
    cloud(780, 115, 1.7, 3)
    cloud(1040, 66, 1.15, 4)
    cloud(300, 175, 0.8, 5)
    cloud(930, 195, 0.7, 6)
    cloud(620, 150, 0.6, 7)

    # --- mountain layers (far -> near)
    def ridge(base_y, col, amp, step, seed, squash=1.0):
        rnd = random.Random(seed)
        pts = [(0, h), (0, base_y)]
        x = 0
        while x < w:
            x += step
            y = base_y + rnd.randint(-amp, amp) * squash
            pts.append((x, y))
        pts += [(w, base_y), (w, h)]
        d.polygon(pts, fill=col)

    ridge(318, (152, 186, 216, 255), 46, 95, 11)     # far hazy blue
    ridge(360, (124, 168, 196, 255), 38, 80, 22)     # mid blue
    ridge(398, (98, 156, 152, 255), 30, 64, 33)      # near teal-green

    # --- rolling hills
    def hills(base_y, col, amp, seed, freq=0.0075):
        rnd = random.Random(seed)
        ph1, ph2 = rnd.uniform(0, 6.28), rnd.uniform(0, 6.28)
        pts = [(0, h)]
        for x in range(0, w + 8, 8):
            y = base_y + math.sin(x * freq + ph1) * amp + math.sin(x * freq * 2.6 + ph2) * amp * 0.4
            pts.append((x, y))
        pts.append((w, h))
        d.polygon(pts, fill=col)

    hills(412, (122, 190, 112, 255), 24, 44)
    hills(442, (98, 172, 96, 255), 20, 55)

    # --- little trees on the hill ridges
    rnd = random.Random(77)
    for _ in range(26):
        tx = rnd.randint(20, w - 20)
        ty = 412 + int(math.sin(tx * 0.0075 + 1.3) * 24) - 2
        s = rnd.randint(5, 9)
        d.polygon([(tx, ty - s * 2), (tx - s, ty), (tx + s, ty)], fill=(46, 116, 66, 255))
        d.rectangle([tx - 1, ty, tx + 1, ty + 3], fill=(70, 52, 38, 255))

    # --- ground base + grass speckles (mostly hidden by terrain, fills craters view)
    d.rectangle([0, 448, w, h], fill=(96, 172, 94, 255))
    rnd = random.Random(99)
    for _ in range(1400):
        x = rnd.randint(0, w - 1)
        y = rnd.randint(415, h - 1)
        g = rnd.choice([(80, 150, 78), (108, 180, 98), (132, 200, 114), (66, 134, 70)])
        d.point((x, y), fill=g + (255,))
    # dirt patches peeking through
    for _ in range(160):
        x = rnd.randint(0, w - 1)
        y = rnd.randint(470, h - 1)
        d.ellipse([x, y, x + rnd.randint(3, 8), y + rnd.randint(2, 5)],
                  fill=(148, 112, 74, 255))

    img.save(os.path.join(OUT, "bg_battle.png"))
    print("bg_battle.png")


# ====================================================================== MENU ART
def _tank_silhouette(d, cx, base, facing, s, col):
    w_t, h_t = 52 * s, 12 * s
    d.rounded_rectangle([cx - w_t / 2, base - h_t, cx + w_t / 2, base],
                        radius=int(3 * s), fill=col)
    for i in range(7):
        x = cx - w_t / 2 + (i + 0.5) * (w_t / 7)
        d.line([(x, base - h_t + 2 * s), (x, base - 3 * s)],
               fill=(14, 8, 16, 255), width=max(int(s), 1))
    y1 = base - h_t
    hw, hh = 44 * s, 12 * s
    d.rounded_rectangle([cx - hw / 2, y1 - hh, cx + hw / 2, y1],
                        radius=int(2 * s), fill=col)
    # slope front
    fx = cx + hw / 2 * facing
    d.polygon([(fx, y1 - hh), (fx + 5 * s * facing, y1 - hh + 5 * s),
               (fx + 5 * s * facing, y1), (fx, y1)], fill=col)
    tw, th = 22 * s, 10 * s
    tx = cx - tw / 2 + 3 * s * facing
    ty = y1 - hh
    d.rounded_rectangle([tx, ty - th, tx + tw, ty], radius=int(2 * s), fill=col)
    bx = tx + (tw if facing > 0 else 0)
    by = ty - th * 0.55
    ex = bx + facing * 34 * s
    d.rectangle([min(bx, ex), by - 2.2 * s, max(bx, ex), by + 2.2 * s], fill=col)


def make_menu_bg(w=1152, h=648):
    img = Image.new("RGBA", (w, h))
    d = ImageDraw.Draw(img)

    # --- sunset gradient (purple -> crimson -> orange -> gold)
    stops = [(0.0, (52, 26, 84)), (0.30, (122, 40, 84)), (0.55, (204, 84, 58)),
             (0.78, (244, 146, 60)), (1.0, (252, 206, 110))]
    for y in range(h):
        t = y / h
        for i in range(len(stops) - 1):
            t0, c0 = stops[i]
            t1, c1 = stops[i + 1]
            if t0 <= t <= t1:
                k = (t - t0) / (t1 - t0)
                c = tuple(int(c0[j] + (c1[j] - c0[j]) * k) for j in range(3))
                break
        d.line([(0, y), (w, y)], fill=c + (255,))

    # --- sun + glow
    sx, sy, sr = 510, 415, 78
    for r in range(sr + 90, sr, -8):
        a = int(70 * (1 - (r - sr) / 90))
        d.ellipse([sx - r, sy - r, sx + r, sy + r], fill=(255, 224, 150, max(a, 6)))
    d.ellipse([sx - sr, sy - sr, sx + sr, sy + sr], fill=(255, 240, 185, 255))

    # --- dark streak clouds
    rnd = random.Random(5)
    for i in range(9):
        cy = 70 + i * 36 + rnd.randint(-8, 8)
        cw = rnd.randint(260, 560)
        cx = rnd.randint(-100, w - 80)
        col = (44, 24, 64, rnd.randint(130, 205))
        d.rounded_rectangle([cx, cy, cx + cw, cy + rnd.randint(9, 20)], radius=7, fill=col)
    # a few bright rim clouds
    for i in range(4):
        cy = 140 + i * 58 + rnd.randint(-6, 6)
        cx = rnd.randint(0, w - 260)
        d.rounded_rectangle([cx, cy, cx + rnd.randint(160, 300), cy + 6],
                            radius=4, fill=(255, 190, 130, 120))

    # --- water band with reflections
    water_y = 452
    d.rectangle([0, water_y, w, water_y + 26], fill=(86, 38, 74, 255))
    for _ in range(90):
        x = rnd.randint(0, w - 1)
        y = rnd.randint(water_y + 2, water_y + 24)
        ln = rnd.randint(6, 26)
        col = (255, 190, 120, rnd.randint(60, 150)) if x > sx - 160 and x < sx + 160 \
            else (150, 80, 110, rnd.randint(50, 120))
        d.line([(x, y), (x + ln, y)], fill=col)

    # --- harbor silhouettes: ships + cranes + dock
    sil = (36, 20, 46, 255)
    sil2 = (48, 26, 56, 255)
    # ships on water
    for ship_x, ship_w, ship_h in [(90, 170, 26), (300, 120, 20), (840, 200, 30)]:
        base = water_y + 18
        d.polygon([(ship_x, base), (ship_x + ship_w, base),
                   (ship_x + ship_w - 20, base + ship_h), (ship_x + 16, base + ship_h)],
                  fill=sil)
        d.rectangle([ship_x + 34, base - 36, ship_x + 78, base], fill=sil)
        d.rectangle([ship_x + 50, base - 58, ship_x + 57, base - 36], fill=sil)
        d.rectangle([ship_x + 96, base - 22, ship_x + 122, base], fill=sil2)
    # cranes
    for cx, arm in [(56, 130), (196, -100), (986, -130), (1102, -110)]:
        top = 236
        d.rectangle([cx, top, cx + 11, water_y + 24], fill=sil)
        d.rectangle([min(cx, cx + arm), top, max(cx + 11, cx + arm + 11), top + 11], fill=sil)
        d.line([(cx + 5, top + 11), (cx + 5 + arm * 0.65, top + 66)], fill=sil, width=4)
        d.line([(cx + 5, top), (cx + 5 + arm * 0.4, top - 34)], fill=sil, width=3)
    # dock line
    d.rectangle([0, water_y - 6, w, water_y + 2], fill=sil)

    # --- explosions near horizon
    for ex, ey, er in [(648, 430, 52), (716, 402, 34), (600, 448, 26)]:
        for r in range(er, 4, -7):
            a = int(160 * (r / er))
            d.ellipse([ex - r, ey - r, ex + r, ey + r],
                      fill=(255, 186 - r, 58, max(a, 10)))
        d.ellipse([ex - 9, ey - 9, ex + 9, ey + 9], fill=(255, 250, 225, 255))
        # smoke puffs
        for i in range(4):
            px = ex + rnd.randint(-24, 24)
            py = ey - er - rnd.randint(4, 30)
            pr = rnd.randint(7, 14)
            d.ellipse([px - pr, py - pr, px + pr, py + pr],
                      fill=(60, 44, 66, rnd.randint(90, 160)))

    # --- ground silhouette
    d.rectangle([0, 478, w, h], fill=(28, 17, 34, 255))
    for _ in range(70):
        x = rnd.randint(0, w)
        y = rnd.randint(484, h - 6)
        s = rnd.randint(3, 10)
        d.rectangle([x, y, x + s, y + max(s // 2, 2)], fill=(44, 28, 50, 255))

    # --- big tank silhouettes facing center (real sprite art when available)
    dark = (22, 13, 26, 255)
    menu_tank_path = os.path.join(OUT, "menu_tank.png")
    if os.path.exists(menu_tank_path):
        src = Image.open(menu_tank_path).convert("RGBA")
        for cx, base_y, flip in [(175, 636, False), (965, 630, True)]:
            s = 3.6
            tw, th = int(src.width * s), int(src.height * s)
            t = src.resize((tw, th), Image.LANCZOS)
            if flip:
                t = t.transpose(Image.FLIP_LEFT_RIGHT)
            # tint to silhouette color, keep alpha
            solid = Image.new("RGBA", t.size, dark)
            solid.putalpha(t.getchannel("A"))
            img.alpha_composite(solid, (int(cx - tw / 2), int(base_y - th)))
    else:
        _tank_silhouette(d, 175, 620, 1, 3.6, dark)
        _tank_silhouette(d, 965, 612, -1, 3.6, dark)

    # ============== LOGO (two lines, gold gradient + outline + shadow)
    font = ImageFont.truetype(FONT_IMPACT, 108)
    lines = ["IRONCLAD", "SKIRMISH"]

    def text_block(text, fnt):
        tmp = Image.new("L", (w, 200), 0)
        td = ImageDraw.Draw(tmp)
        td.text((0, 0), text, font=fnt, fill=255)
        bbox = tmp.getbbox()
        return tmp.crop(bbox)

    def draw_word(text, fnt, cx, top):
        m = text_block(text, fnt)
        bw, bh = m.size
        x = int(cx - bw / 2)
        # shadow
        sh = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        sh.paste((18, 8, 4, 190), (0, 0), m.filter(ImageFilter.MaxFilter(3)))
        img.alpha_composite(sh, (x + 7, top + 9))
        # outline
        ol = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        ol.paste((56, 28, 8, 255), (0, 0), m.filter(ImageFilter.MaxFilter(9)))
        img.alpha_composite(ol, (x, top))
        # gold vertical gradient fill
        grad = Image.new("RGBA", (bw, bh))
        gd = ImageDraw.Draw(grad)
        for yy in range(bh):
            t = yy / max(bh - 1, 1)
            if t < 0.42:
                k = t / 0.42
                c = (255, 244, 190) if k < 0.5 else (255, 226, 130)
                if k >= 0.5:
                    k2 = (k - 0.5) / 0.5
                    c = (int(255 + (246 - 255) * k2),
                         int(226 + (178 - 226) * k2),
                         int(130 + (58 - 130) * k2))
            elif t < 0.8:
                k = (t - 0.42) / 0.38
                c = (int(246 - 30 * k), int(178 - 60 * k), int(58 - 18 * k))
            else:
                c = (208, 108, 34)
            gd.line([(0, yy), (bw, yy)], fill=c + (255,))
        # bevel highlight top rows
        gd.line([(0, 1), (bw, 1)], fill=(255, 255, 240, 255))
        # apply text as alpha
        grad.putalpha(m)
        img.alpha_composite(grad, (x, top))
        return bh

    y = 58
    y += draw_word(lines[0], font, w // 2, y) + 4
    draw_word(lines[1], font, w // 2, y)

    # --- subtitle
    fsub = ImageFont.truetype(FONT_BOLD, 27)
    stmp = Image.new("L", (w, 60), 0)
    std = ImageDraw.Draw(stmp)
    std.text((0, 0), "TURN-BASED TANK ARTILLERY", font=fsub, fill=255)
    sb = stmp.getbbox()
    stmp = stmp.crop(sb)
    sw, shh = stmp.size
    sxp = int((w - sw) / 2)
    syp = 300
    sol = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    sol.paste((40, 18, 8, 255), (0, 0), stmp.filter(ImageFilter.MaxFilter(7)))
    img.alpha_composite(sol, (sxp, syp))
    stxt = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    stxt.paste((255, 245, 225, 255), (0, 0), stmp)
    img.alpha_composite(stxt, (sxp, syp))

    img.save(os.path.join(OUT, "menu_art.png"))
    print("menu_art.png")


# ============================================================ SOURCE TANKS (v3)
def _straighten_barrel(barrel: Image.Image) -> Image.Image:
    """Rotate the barrel until its axis is horizontal, trim, center the base edge."""
    img = barrel.convert("RGBA")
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
        ang = math.degrees(math.atan2(ym - yb, x1 - x0))
        img = img.rotate(ang, resample=Image.BICUBIC, expand=True, fillcolor=(0, 0, 0, 0))
        a = np.asarray(img)
        m = a[..., 3] > 60
        ys, xs = np.nonzero(m)
        img = img.crop((int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1))
    # center the base edge vertically so the pivot sits at (0, h/2)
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
    if extra > 0:            # base too low  -> pad top
        canvas = Image.new("RGBA", (img.width, h + extra), (0, 0, 0, 0))
        canvas.paste(img, (0, extra))
        img = canvas
    elif extra < 0:          # base too high -> pad bottom
        canvas = Image.new("RGBA", (img.width, h - extra), (0, 0, 0, 0))
        canvas.paste(img, (0, 0))
        img = canvas
    return img


def _hue_shift(img: Image.Image, target_deg: float) -> Image.Image:
    """Recolor by rotating hue to target_deg while keeping shading/detail."""
    rgba = img.convert("RGBA")
    hsv = rgba.convert("RGB").convert("HSV")
    h, s, v = hsv.split()
    ha = np.asarray(h, dtype=np.int16)
    sa = np.asarray(s, dtype=np.int16)
    sel = sa > 55
    med = float(np.median(ha[sel])) if int(sel.sum()) > 100 else 0.0
    delta = int(round(target_deg * 255.0 / 360.0 - med)) & 255
    h2 = h.point(lambda x, d=delta: (x + d) & 255)
    out = Image.merge("HSV", (h2, s, v)).convert("RGB")
    out.putalpha(rgba.getchannel("A"))
    return out


def make_tanks() -> None:
    """Build in-game tanks (hull + separate rotating barrel) from the source art."""
    if not (os.path.exists(SRC_HULL) and os.path.exists(SRC_BARREL)):
        print("source art missing -> fallback to procedural tanks")
        make_tank("tank_player.png", (74, 124, 58), (48, 86, 38), (112, 166, 90))
        make_tank("tank_enemy.png", (156, 82, 52), (116, 56, 36), (192, 116, 82))
        make_tank("tank_enemy2.png", (96, 102, 134), (66, 72, 100), (132, 140, 174))
        return
    hull = Image.open(SRC_HULL).convert("RGBA")
    barrel = _straighten_barrel(Image.open(SRC_BARREL).convert("RGBA"))
    gh = hull.resize((GAME_W, GAME_H), Image.LANCZOS)
    k = GAME_W / hull.width
    bw = max(4, int(round(barrel.width * k)))
    bh = max(2, int(round(barrel.height * k)))
    gb = barrel.resize((bw, bh), Image.LANCZOS)
    print(f"hull -> {gh.size}, barrel -> {gb.size} (pivot y={bh / 2.0})")
    variants = [
        ("tank_player.png", "barrel_player.png", 100.0),   # green
        ("tank_enemy.png", "barrel_enemy.png", 14.0),      # rust red
        ("tank_enemy2.png", "barrel_enemy2.png", 218.0),   # steel blue
    ]
    for hname, bname, hue in variants:
        _hue_shift(gh, hue).save(os.path.join(OUT, hname))
        _hue_shift(gb, hue).save(os.path.join(OUT, bname))
        print(hname, "/", bname)
    # native composite for the menu key art
    comp = Image.new("RGBA",
                     (max(hull.width, int(SOCKET[0]) + barrel.width), hull.height),
                     (0, 0, 0, 0))
    comp.alpha_composite(hull)
    comp.alpha_composite(barrel,
                         (int(SOCKET[0]), int(round(SOCKET[1] - barrel.height / 2.0))))
    comp.save(os.path.join(OUT, "menu_tank.png"))
    print("menu_tank.png", comp.size)


# ============================================================== ANIMATIONS (v4)
# Road-wheel hubs measured on the source hull (native 206x106 space).
WHEELS = [(36.0, 90.0), (62.0, 90.0), (89.0, 90.0), (114.0, 90.0), (142.0, 90.0)]
WHEEL_R = 10.5
WALK_FRAMES = 8
IDLE_FRAMES = 4
SHOOT_FRAMES = 5         # muzzle flash + drifting gun smoke
HIT_FRAMES = 4           # white impact flash
TREAD_ROWS = (99, 106)   # bottom track band (cleats)
TREAD_PERIOD = 12        # native px between cleats -> divides WALK_FRAMES
HIT_ALPHA = (0.9, 0.5, 0.22, 0.0)   # flash strength per hit frame


def _rotate_wheel(img: Image.Image, cx: float, cy: float, r: float, ang: float) -> None:
    """Spin one road-wheel hub in place (circular mask, keeps the silhouette)."""
    if ang % 360 == 0:
        return
    box = (int(cx - r) - 1, int(cy - r) - 1, int(cx + r) + 2, int(cy + r) + 2)
    patch = img.crop(box)
    lx, ly = cx - box[0], cy - box[1]
    rot = patch.rotate(ang, resample=Image.BICUBIC, center=(lx, ly))
    mask = Image.new("L", patch.size, 0)
    ImageDraw.Draw(mask).ellipse([lx - r, ly - r, lx + r, ly + r], fill=255)
    img.paste(rot, (box[0], box[1]), mask)


def _tread_notches(img: Image.Image, phase: int) -> None:
    """Dark cleats scrolling rearward along the bottom track band (seamless loop)."""
    a = np.asarray(img).astype(np.float32)
    y0, y1 = TREAD_ROWS
    xs = np.arange(img.width)
    notch = ((xs + phase) % TREAD_PERIOD) < 4
    band = a[y0:y1]
    band[..., :3] *= np.where(notch[None, :], 0.62, 1.0)[..., None]
    img.paste(Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)))


def _idle_puffs(img: Image.Image, k: int) -> None:
    """Exhaust smoke over the rear deck: two overlapping puff lifecycles (seamless)."""
    ex, ey = 27.0, 14.0     # rear deck / exhaust point (top-left, verified empty above)
    n = IDLE_FRAMES
    ov = Image.new("RGBA", img.size, (100, 96, 90, 0))  # constant RGB -> no dark fringe
    d = ImageDraw.Draw(ov)
    for p in (k, (k + 1) % n):
        t = p / float(n)
        px, py = ex - 3.0 * t, ey - (2.0 + 11.0 * t)
        r = 2.2 + 5.6 * t
        aa = int((0.72 * (1.0 - t) ** 1.3 + 0.08) * 255)
        d.ellipse([px - r, py - r, px + r, py + r], fill=(96, 92, 86, aa))
        hr = r * 0.55
        d.ellipse([px - hr - r * 0.15, py - hr - r * 0.2,
                   px + hr - r * 0.15, py + hr - r * 0.2],
                  fill=(134, 130, 122, int(aa * 0.7)))
    img.alpha_composite(ov)


def _muzzle_burst(img: Image.Image, k: int) -> None:
    """Gun flash + drifting smoke at the barrel socket (native coords, post-hue-shift)."""
    sx, sy = SOCKET
    ox, oy = -2.5 * k, -3.2 * k          # smoke drifts up and rearward
    d = ImageDraw.Draw(img)
    if k <= 1:
        t = float(k)
        r = 16.0 - 6.0 * t               # flash shrinks fast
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
        smoke_r = (0.0, 5.5, 7.6, 9.6, 11.2)[k]
        cx, cy = sx + ox, sy + oy
        d.ellipse([cx - smoke_r, cy - smoke_r, cx + smoke_r, cy + smoke_r],
                  fill=(122, 118, 112, smoke_a))
        hr = smoke_r * 0.55
        d.ellipse([cx - hr - 1.0, cy - hr - 1.5, cx + hr - 1.0, cy + hr - 1.5],
                  fill=(158, 154, 147, int(smoke_a * 0.75)))


def _hit_flash(img: Image.Image, k: int) -> None:
    """White impact flash over the hull silhouette (composited after hue-shift)."""
    a = HIT_ALPHA[k]
    if a <= 0.0:
        return
    aa = int(a * 255)
    mask = img.getchannel("A")
    white = Image.new("RGBA", img.size, (255, 255, 255, 0))
    white.putalpha(mask.point(lambda m, v=aa: int(m * v / 255.0)))
    img.alpha_composite(white)


def make_animations() -> None:
    """Bake walk (tread scroll + spinning hubs), idle (exhaust), shoot and hit strips."""
    if not os.path.exists(SRC_HULL):
        print("animations: src_hull.png missing -> skip")
        return
    hull = Image.open(SRC_HULL).convert("RGBA")
    teams = [("player", 100.0), ("enemy", 14.0), ("enemy2", 218.0)]
    for name, hue in teams:
        for k in range(WALK_FRAMES):
            f = hull.copy()
            for cx, cy in WHEELS:
                _rotate_wheel(f, cx, cy, WHEEL_R, -45.0 * k)   # clockwise = rolling right
            _tread_notches(f, 3 * k)                           # shifts left -> rearward
            g = f.resize((GAME_W, GAME_H), Image.LANCZOS)
            _hue_shift(g, hue).save(os.path.join(OUT, f"walk_{name}_{k}.png"))
        for k in range(IDLE_FRAMES):
            g = _hue_shift(hull.resize((GAME_W, GAME_H), Image.LANCZOS), hue)
            puff = Image.new("RGBA", hull.size, (100, 96, 90, 0))
            _idle_puffs(puff, k)
            g.alpha_composite(puff.resize((GAME_W, GAME_H), Image.LANCZOS))
            g.save(os.path.join(OUT, f"idle_{name}_{k}.png"))
        for k in range(SHOOT_FRAMES):
            g = _hue_shift(hull.resize((GAME_W, GAME_H), Image.LANCZOS), hue)
            burst = Image.new("RGBA", hull.size, (150, 140, 120, 0))
            _muzzle_burst(burst, k)
            g.alpha_composite(burst.resize((GAME_W, GAME_H), Image.LANCZOS))
            g.save(os.path.join(OUT, f"shoot_{name}_{k}.png"))
        for k in range(HIT_FRAMES):
            g = _hue_shift(hull.resize((GAME_W, GAME_H), Image.LANCZOS), hue)
            _hit_flash(g, k)
            g.save(os.path.join(OUT, f"hit_{name}_{k}.png"))
    print(f"animations: {len(teams)} x ({WALK_FRAMES} walk + {IDLE_FRAMES} idle"
          f" + {SHOOT_FRAMES} shoot + {HIT_FRAMES} hit)")


# ========================================================================= TANKS
def make_tank(name, body, body_dark, body_light, tread=(42, 42, 46)):
    """Detailed side-view pixel tank, facing right, no barrel (drawn in engine)."""
    W, H = 52, 34
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    outline = (22, 18, 20, 255)

    # ---- treads
    d.rounded_rectangle([3, 21, 49, 32], radius=3, fill=tread)
    # cleats
    for i in range(8):
        x = 6 + i * 6
        d.line([(x, 22), (x, 31)], fill=(68, 68, 74, 255))
    # wheels
    for wx in (10, 19, 28, 37, 45):
        d.ellipse([wx - 4, 23, wx + 4, 31], fill=(102, 102, 110, 255))
        d.ellipse([wx - 2, 25, wx + 2, 29], fill=(148, 148, 156, 255))
    d.line([(5, 22), (47, 22)], fill=(84, 84, 92, 255))     # top track highlight
    d.line([(5, 31), (47, 31)], fill=(20, 20, 24, 255))     # bottom shadow
    d.rounded_rectangle([3, 21, 49, 32], radius=3, outline=outline)

    # ---- hull
    d.rounded_rectangle([5, 10, 47, 22], radius=2, fill=body)
    # front slope
    d.polygon([(47, 10), (51, 15), (51, 22), (47, 22)], fill=body)
    # shading
    d.line([(7, 11), (46, 11)], fill=body_light)
    d.rectangle([6, 18, 51, 21], fill=body_dark)
    d.line([(7, 17), (50, 17)], fill=body_dark)
    # rivet dots
    for rx in (9, 20, 31, 44):
        d.point((rx, 16), fill=body_light)
    # viewport
    d.rectangle([34, 12, 43, 14], fill=(28, 32, 40, 255))
    d.rectangle([34, 12, 43, 12], fill=(70, 78, 90, 255))
    # emblem stripe
    d.rectangle([9, 13, 16, 16], fill=body_light)
    d.rectangle([9, 15, 16, 16], fill=body_dark)
    # exhaust
    d.rectangle([1, 12, 5, 17], fill=(56, 54, 58, 255))
    d.rectangle([1, 12, 5, 13], fill=(84, 82, 86, 255))
    # outline hull
    d.rounded_rectangle([5, 10, 47, 22], radius=2, outline=outline)
    d.line([(47, 10), (51, 15)], fill=outline)
    d.line([(51, 15), (51, 22)], fill=outline)

    # ---- turret with gun socket
    d.rounded_rectangle([17, 3, 37, 12], radius=2, fill=body)
    d.line([(19, 4), (35, 4)], fill=body_light)
    d.rectangle([18, 10, 36, 11], fill=body_dark)
    d.rounded_rectangle([17, 3, 37, 12], radius=2, outline=outline)
    # hatch
    d.rectangle([20, 4, 25, 6], fill=body_dark)
    # commander cupola
    d.rectangle([27, 1, 32, 3], fill=body)
    d.line([(27, 1), (32, 1)], fill=body_light)
    d.rectangle([27, 1, 32, 1], fill=outline)
    # gun socket (barrel base)
    d.ellipse([34, 5, 40, 11], fill=(30, 30, 34, 255))
    d.ellipse([35, 6, 39, 10], fill=(58, 58, 64, 255))

    # ---- headlight
    d.rectangle([49, 15, 51, 17], fill=(255, 226, 122, 255))
    d.point((49, 15), fill=(255, 245, 190, 255))

    img.save(os.path.join(OUT, name))
    print(name)


def make_muzzle_flash():
    """Star-shaped muzzle flash sprite (node child, shown briefly when firing)."""
    S = 26
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = (S - 1) / 2.0
    pts = []
    for i in range(16):
        ang = math.pi * 2.0 * i / 16.0
        rr = 12.5 if i % 2 == 0 else 4.6
        pts.append((c + math.cos(ang) * rr, c + math.sin(ang) * rr))
    d.polygon(pts, fill=(255, 172, 56, 235))
    d.ellipse([c - 5.6, c - 5.6, c + 5.6, c + 5.6], fill=(255, 236, 152, 250))
    d.ellipse([c - 2.6, c - 2.6, c + 2.6, c + 2.6], fill=(255, 255, 244, 255))
    img.save(os.path.join(OUT, "muzzle_flash.png"))
    print("muzzle_flash.png")


def make_cursor():
    S = 34
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = S // 2
    white = (255, 255, 255, 255)
    dark = (10, 14, 24, 220)
    for dx, dy in [(1, 0), (-1, 0), (0, 1), (0, -1)]:
        for i in range(5, 14):
            x, y = c + dx * i, c + dy * i
            for ox, oy in [(0, 0), (1, 0), (0, 1), (1, 1)]:
                d.point((x + ox, y + oy), fill=dark)
    for dx, dy in [(1, 0), (-1, 0), (0, 1), (0, -1)]:
        for i in range(5, 14):
            d.point((c + dx * i, c + dy * i), fill=white)
    d.ellipse([c - 6, c - 6, c + 6, c + 6], outline=white, width=2)
    d.ellipse([c - 6, c - 6, c + 6, c + 6], outline=dark, width=1)
    d.point((c, c), fill=white)
    img.save(os.path.join(OUT, "cursor_aim.png"))
    print("cursor_aim.png")


if __name__ == "__main__":
    make_battle_bg()
    make_tanks()          # builds menu_tank.png + per-team hull/barrel sprites
    make_animations()     # walk/idle/shoot/hit frame strips per team
    make_menu_bg()        # uses menu_tank.png for the key art silhouettes
    make_muzzle_flash()
    make_cursor()
    print("All assets generated (v3).")
