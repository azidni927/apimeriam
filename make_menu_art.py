"""Build the menu artwork   (run from the project root:  python make_menu_art.py)

  art_src/menu_bg1.png -> assets/menu_bg_main.png   main menu backdrop (1152x648)
  art_src/menu_bg2.png -> assets/menu_bg_sub.png    backdrop of every other menu screen
  GAME_TITLE           -> assets/title_logo.png     gold title logo (transparent background)

The backgrounds are painted (not pixel art), so they are resampled to the game's
1152x648 canvas here; main_menu.gd also draws them with linear filtering.
The logo is drawn with art_src/fonts/Anton-Regular.ttf (SIL Open Font License).
To rename the game: change GAME_TITLE, rerun this script, and update
config/name in project.godot.
"""
import os

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "art_src")
ASSETS = os.path.join(HERE, "assets")
GAME_TITLE = "MERIAM API"


def backgrounds():
    for src, dst in (("menu_bg1.png", "menu_bg_main.png"), ("menu_bg2.png", "menu_bg_sub.png")):
        im = Image.open(os.path.join(SRC, src)).convert("RGB").resize((1152, 648), Image.LANCZOS)
        im.save(os.path.join(ASSETS, dst), optimize=True)
        print(dst, im.size)


def logo(text=GAME_TITLE):
    S = 3                                              # supersampling factor
    font = ImageFont.truetype(os.path.join(SRC, "fonts", "Anton-Regular.ttf"), 108 * S)
    pad, track = 24 * S, 3 * S
    widths = [font.getlength(ch) for ch in text]
    W = int(sum(widths) + track * (len(text) - 1)) + pad * 2
    asc, desc = font.getmetrics()
    H = asc + desc + pad * 2 + 10 * S

    def mask(stroke):
        m = Image.new("L", (W, H), 0)
        d = ImageDraw.Draw(m)
        x = pad
        for ch, w in zip(text, widths):
            d.text((x, pad), ch, font=font, fill=255, stroke_width=stroke, stroke_fill=255)
            x += w + track
        return m

    fill, outl = mask(0), mask(7 * S)
    top, bot = fill.getbbox()[1], fill.getbbox()[3]
    # cream gloss band on top, then gold fading to orange
    stops = [(0.00, (255, 247, 205)), (0.30, (255, 238, 165)), (0.305, (253, 205, 86)),
             (0.62, (243, 164, 52)), (1.00, (208, 104, 32))]
    grad = np.zeros((H, W, 3), np.uint8)
    for y in range(H):
        t = min(max((y - top) / max(bot - top, 1), 0), 1)
        for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
            if t0 <= t <= t1:
                k = (t - t0) / max(t1 - t0, 1e-6)
                grad[y, :] = [int(c0[i] + (c1[i] - c0[i]) * k) for i in range(3)]
                break
    canvas = Image.new("RGBA", (W, H + 8 * S), (0, 0, 0, 0))
    canvas.paste(Image.new("RGBA", (W, H), (34, 14, 4, 255)), (0, 0), ImageChops.offset(outl, 0, 7 * S))
    canvas.paste(Image.new("RGBA", (W, H), (58, 28, 10, 255)), (0, 0), outl)
    canvas.paste(Image.fromarray(grad, "RGB").convert("RGBA"), (0, 0), fill)
    hl = ImageChops.subtract(fill, ImageChops.offset(fill, 0, 2 * S))
    canvas.paste(Image.new("RGBA", (W, H), (255, 255, 255, 255)), (0, 0), hl.point(lambda v: int(v * 0.8)))
    canvas = canvas.crop(canvas.getbbox())
    out = canvas.resize((canvas.width // S, canvas.height // S), Image.LANCZOS)
    out.save(os.path.join(ASSETS, "title_logo.png"))
    print("title_logo.png", out.size)


if __name__ == "__main__":
    backgrounds()
    logo()
