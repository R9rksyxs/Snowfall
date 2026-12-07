#!/usr/bin/env python3
"""Generates Resources/AppIcon.iconset (PNG files) for Snowfall.

Run:  python3 scripts/make_icon.py
Then: iconutil -c icns Resources/AppIcon.iconset   (done automatically by build_dmg.sh)
"""
import math
import os

from PIL import Image, ImageChops, ImageDraw, ImageFilter

S = 2048            # working canvas (supersampled 2x)
OUT = 1024          # final master size
BODY = 1648         # icon body at working scale (824 @1x, Apple's grid)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICONSET = os.path.join(ROOT, "Resources", "AppIcon.iconset")


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def squircle_mask(size, body, radius):
    m = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(m)
    off = (size - body) // 2
    d.rounded_rectangle([off, off, off + body, off + body], radius=radius, fill=255)
    return m


def gradient(size, top, bottom):
    g = Image.new("RGB", (size, size))
    px = g.load()
    for y in range(size):
        c = lerp(top, bottom, y / (size - 1))
        for x in range(size):
            px[x, y] = c
    return g


def snowflake_layer(size, cx, cy, arm, width):
    layer = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(layer)

    def line(p, q, w):
        d.line([p, q], fill=255, width=w)
        r = w // 2
        for (x, y) in (p, q):
            d.ellipse([x - r, y - r, x + r, y + r], fill=255)

    for k in range(6):
        ang = math.radians(90 + 60 * k)
        ux, uy = math.cos(ang), -math.sin(ang)
        tip = (cx + ux * arm, cy + uy * arm)
        line((cx, cy), tip, width)
        # two pairs of side branches
        for frac, blen, bw in ((0.50, 0.36, int(width * 0.78)), (0.76, 0.24, int(width * 0.66))):
            bx, by = cx + ux * arm * frac, cy + uy * arm * frac
            for sgn in (-1, 1):
                a2 = ang + sgn * math.radians(55)
                ex = bx + math.cos(a2) * arm * blen
                ey = by - math.sin(a2) * arm * blen
                line((bx, by), (ex, ey), bw)
    return layer


def build_master():
    canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    mask = squircle_mask(S, BODY, 370)

    # soft drop shadow
    shadow = Image.new("L", (S, S), 0)
    shadow.paste(mask, (0, 18))
    shadow = shadow.filter(ImageFilter.GaussianBlur(26))
    shadow_rgba = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    shadow_rgba.putalpha(shadow.point(lambda v: int(v * 0.35)))
    canvas = Image.alpha_composite(canvas, shadow_rgba)

    # body: deep midnight blue to winter slate
    body = gradient(S, (14, 24, 52), (46, 78, 130)).convert("RGBA")
    # faint radial glow behind the flake
    glow = Image.new("L", (S, S), 0)
    gd = ImageDraw.Draw(glow)
    gd.ellipse([S // 2 - 620, S // 2 - 620, S // 2 + 620, S // 2 + 620], fill=70)
    glow = glow.filter(ImageFilter.GaussianBlur(260))
    glow_rgba = Image.new("RGBA", (S, S), (150, 190, 255, 0))
    glow_rgba.putalpha(glow)
    body = Image.alpha_composite(body, glow_rgba)
    body.putalpha(mask)
    canvas = Image.alpha_composite(canvas, body)

    # subtle top edge highlight
    edge = ImageChops.subtract(mask, mask.filter(ImageFilter.GaussianBlur(3)).transform(
        (S, S), Image.AFFINE, (1, 0, 0, 0, 1, -8)))
    hl = Image.new("RGBA", (S, S), (255, 255, 255, 0))
    hl.putalpha(edge.point(lambda v: int(v * 0.35)))
    canvas = Image.alpha_composite(canvas, hl)

    # the snowflake
    flake = snowflake_layer(S, S // 2, S // 2 + 6, arm=560, width=74)
    halo = flake.filter(ImageFilter.GaussianBlur(34)).point(lambda v: int(v * 0.55))
    halo_rgba = Image.new("RGBA", (S, S), (170, 205, 255, 0))
    halo_rgba.putalpha(halo)
    canvas = Image.alpha_composite(canvas, halo_rgba)
    flake_rgba = Image.new("RGBA", (S, S), (255, 255, 255, 0))
    flake_rgba.putalpha(flake)
    canvas = Image.alpha_composite(canvas, flake_rgba)

    # three tiny drifting flakes for rhythm
    dots = Image.new("L", (S, S), 0)
    dd = ImageDraw.Draw(dots)
    for (x, y, r) in ((560, 520, 20), (1530, 640, 14), (1420, 1490, 18)):
        dd.ellipse([x - r, y - r, x + r, y + r], fill=210)
    dots_rgba = Image.new("RGBA", (S, S), (255, 255, 255, 0))
    dots_rgba.putalpha(dots.filter(ImageFilter.GaussianBlur(1.5)))
    canvas = Image.alpha_composite(canvas, dots_rgba)

    return canvas.resize((OUT, OUT), Image.LANCZOS)


def main():
    master = build_master()
    os.makedirs(ICONSET, exist_ok=True)
    sizes = {
        "icon_16x16.png": 16,
        "icon_16x16@2x.png": 32,
        "icon_32x32.png": 32,
        "icon_32x32@2x.png": 64,
        "icon_128x128.png": 128,
        "icon_128x128@2x.png": 256,
        "icon_256x256.png": 256,
        "icon_256x256@2x.png": 512,
        "icon_512x512.png": 512,
        "icon_512x512@2x.png": 1024,
    }
    for name, px in sizes.items():
        master.resize((px, px), Image.LANCZOS).save(os.path.join(ICONSET, name))
    master.save(os.path.join(ROOT, "Resources", "icon-preview.png"))
    print("iconset written to", ICONSET)


if __name__ == "__main__":
    main()
