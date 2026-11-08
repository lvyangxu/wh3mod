#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Brand image for the Steam Workshop collection "事务官大队小工具".

Uses the official WH3 library key art (Steam CDN) plus the two mod motifs:
a skill-tree check rune and the executioner's axe item icon.
"""

from __future__ import annotations

import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont, ImageOps

ROOT = Path(r"E:\dev\wh3mod")
ART = ROOT / "_analysis" / "wh3_library_hero.jpg"
AXE_SCREEN = ROOT / "_analysis" / "screen_after_drag.png"
OUT = ROOT / "collections" / "agent-squad-toolkit"
OUT.mkdir(parents=True, exist_ok=True)

SIZE = 512
GOLD = (214, 171, 90)
GOLD_LIGHT = (250, 231, 178)
GOLD_DARK = (117, 73, 28)
INK = (15, 10, 7)
BLUE = (70, 155, 255)

CN = r"C:\Windows\Fonts\msyhbd.ttc"
CN_FB = r"C:\Windows\Fonts\simhei.ttf"
EN = r"C:\Windows\Fonts\constanb.ttf"
EN_FB = r"C:\Windows\Fonts\georgiab.ttf"


def font(path, fallback, size):
    for p in (path, fallback):
        try:
            return ImageFont.truetype(p, size)
        except OSError:
            pass
    raise RuntimeError("font")


def spaced(d, xy, text, f, fill, spacing=2):
    widths = [d.textlength(ch, font=f) for ch in text]
    total = sum(widths) + spacing * (len(text) - 1)
    x, y = xy
    x -= total / 2
    for ch, w in zip(text, widths):
        d.text((x, y), ch, font=f, fill=fill)
        x += w + spacing


def skill_rune(size=122):
    pad = 18
    full = size + pad * 2
    im = Image.new("RGBA", (full, full), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    c = (full // 2, full // 2)
    r = size // 2 - 4

    glow = Image.new("RGBA", im.size, (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse((c[0] - r - 8, c[1] - r - 8, c[0] + r + 8, c[1] + r + 8), fill=BLUE + (80,))
    im.alpha_composite(glow.filter(ImageFilter.GaussianBlur(9)))

    d.ellipse((c[0] - r, c[1] - r, c[0] + r, c[1] + r), fill=(8, 16, 28, 245))
    d.ellipse((c[0] - r, c[1] - r, c[0] + r, c[1] + r), outline=GOLD_DARK + (255,), width=5)
    d.ellipse((c[0] - r + 4, c[1] - r + 4, c[0] + r - 4, c[1] + r - 4), outline=GOLD + (255,), width=2)
    for i in range(12):
        a = math.radians(i * 30 + 15)
        d.line((c[0] + math.cos(a) * (r - 9), c[1] + math.sin(a) * (r - 9),
                c[0] + math.cos(a) * (r - 16), c[1] + math.sin(a) * (r - 16)),
               fill=GOLD + (190,), width=2)

    pts = [(c[0] - r * 0.38, c[1] + r * 0.02),
           (c[0] - r * 0.08, c[1] + r * 0.28),
           (c[0] + r * 0.42, c[1] - r * 0.32)]
    d.line(pts, fill=(0, 0, 0, 230), width=max(9, size // 11), joint="curve")
    d.line(pts, fill=GOLD_LIGHT + (255,), width=max(6, size // 16), joint="curve")
    for x, y in pts:
        rr = max(4, size // 28)
        d.ellipse((x - rr, y - rr, x + rr, y + rr), fill=GOLD_LIGHT + (255,))
    for ang in (-135, -45, 135):
        a = math.radians(ang)
        nx, ny = c[0] + math.cos(a) * (r + 1), c[1] + math.sin(a) * (r + 1)
        d.ellipse((nx - 6, ny - 6, nx + 6, ny + 6), fill=(10, 25, 45, 255), outline=GOLD + (255,), width=2)
    return im


def axe_badge(size=112):
    screen = Image.open(AXE_SCREEN).convert("RGB")
    icon = screen.crop((3238, 792, 3348, 908)).convert("RGBA")
    icon = ImageOps.fit(icon, (size, size), method=Image.LANCZOS)
    icon = icon.filter(ImageFilter.UnsharpMask(radius=2, percent=130, threshold=2))

    pad = max(8, size // 9)
    full = size + pad * 2
    im = Image.new("RGBA", (full, full), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle((0, 0, full - 1, full - 1), radius=pad // 2, fill=(20, 14, 10, 255))
    d.rounded_rectangle((2, 2, full - 3, full - 3), radius=pad // 2, outline=GOLD_DARK + (255,), width=3)
    d.rounded_rectangle((5, 5, full - 6, full - 6), radius=pad // 3, outline=GOLD + (255,), width=2)
    im.paste(icon, (pad, pad), icon)
    d.rectangle((pad - 1, pad - 1, pad + size, pad + size), outline=GOLD_LIGHT + (180,), width=1)
    return im


def base():
    im = Image.open(ART).convert("RGB")
    # mage + soldiers on the left: a squad of agents/heroes
    bg = ImageOps.fit(im, (SIZE, SIZE), method=Image.LANCZOS, centering=(0.36, 0.5))
    bg = ImageEnhance.Brightness(bg).enhance(0.86)
    bg = ImageEnhance.Contrast(bg).enhance(1.12)
    canvas = bg.convert("RGBA")
    canvas.alpha_composite(Image.new("RGBA", canvas.size, (6, 10, 23, 42)))

    grad = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    gd = ImageDraw.Draw(grad)
    for y in range(180):
        gd.line((0, y, SIZE, y), fill=(0, 0, 0, int(165 * (1 - y / 180))))
    for y in range(340, SIZE):
        gd.line((0, y, SIZE, y), fill=(0, 0, 0, int(205 * (y - 340) / (SIZE - 340))))
    canvas.alpha_composite(grad)

    mask = Image.new("L", (SIZE, SIZE), 0)
    vd = ImageDraw.Draw(mask)
    vd.ellipse((-SIZE * 0.25, -SIZE * 0.25, SIZE * 1.25, SIZE * 1.25), fill=255)
    mask = mask.filter(ImageFilter.GaussianBlur(SIZE * 0.18))
    inv = mask.point(lambda v: int((255 - v) * 190 / 255))
    dark = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    dark.putalpha(inv)
    canvas.alpha_composite(dark)
    return canvas


def border(canvas):
    d = ImageDraw.Draw(canvas)
    d.rectangle((8, 8, SIZE - 9, SIZE - 9), outline=GOLD_DARK + (255,), width=4)
    d.rectangle((11, 11, SIZE - 12, SIZE - 12), outline=GOLD + (255,), width=2)
    d.rectangle((17, 17, SIZE - 18, SIZE - 18), outline=GOLD_LIGHT + (120,), width=1)
    for cx, cy in ((15, 15), (SIZE - 16, 15), (15, SIZE - 16), (SIZE - 16, SIZE - 16)):
        d.polygon([(cx, cy - 7), (cx + 7, cy), (cx, cy + 7), (cx - 7, cy)],
                  fill=GOLD_LIGHT + (255,), outline=GOLD_DARK + (255,))


def main():
    canvas = base()
    d = ImageDraw.Draw(canvas)

    f_small = font(EN, EN_FB, 11)
    spaced(d, (SIZE // 2, 26), "TOTAL WAR : WARHAMMER III", f_small, (0, 0, 0, 220), 2)
    spaced(d, (SIZE // 2, 24), "TOTAL WAR : WARHAMMER III", f_small, GOLD_LIGHT + (245,), 2)

    # two tool medallions, linked like a small collection crest
    rune = skill_rune(116)
    axe = axe_badge(106)
    canvas.alpha_composite(rune, (22, 34))
    canvas.alpha_composite(axe, (362, 40))

    # chain / divider between the two tools
    ly = 96
    d.line((190, ly, 236, ly), fill=GOLD_DARK + (230,), width=3)
    d.line((276, ly, 360, ly), fill=GOLD_DARK + (230,), width=3)
    d.polygon([(256, ly - 10), (266, ly), (256, ly + 10), (246, ly)],
              fill=GOLD_LIGHT + (255,), outline=GOLD_DARK + (255,))

    # bottom plaque
    d.rounded_rectangle((22, 368, SIZE - 23, 500), radius=10, fill=(8, 6, 5, 212))
    d.rounded_rectangle((22, 368, SIZE - 23, 500), radius=10, outline=GOLD_DARK + (255,), width=2)
    d.rounded_rectangle((26, 372, SIZE - 27, 496), radius=8, outline=GOLD + (120,), width=1)

    f_main = font(CN, CN_FB, 54)
    d.text((SIZE // 2, 407 + 3), "事务官大队", font=f_main, fill=(0, 0, 0, 235),
           stroke_width=4, stroke_fill=(0, 0, 0, 235), anchor="mm")
    d.text((SIZE // 2, 407), "事务官大队", font=f_main, fill=GOLD_LIGHT + (255,),
           stroke_width=3, stroke_fill=INK + (255,), anchor="mm")

    f_sub = font(CN, CN_FB, 20)
    d.text((SIZE // 2, 454), "小工具合集", font=f_sub, fill=(225, 210, 180, 245), anchor="ma")
    f_en = font(EN, EN_FB, 10)
    spaced(d, (SIZE // 2, 481), "AGENT SQUAD TOOLKIT", f_en, GOLD + (235,), 2)
    border(canvas)

    canvas.save(OUT / "brand.png")
    print("saved", OUT / "brand.png", canvas.size)


if __name__ == "__main__":
    main()
