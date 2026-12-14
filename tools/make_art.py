"""Draws the HIVEMIND logo and sidebar icons used by the in-game menu.

Run:  python tools/make_art.py
Writes PNGs into HostTools/Assets/. Icons are white on transparent so the
menu can tint them; the logo keeps its own colours.
"""
import math
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "HostTools", "Assets")
os.makedirs(OUT, exist_ok=True)

AMBER = (245, 165, 36)
GOLD = (255, 205, 90)
DARK = (16, 19, 24)
FONT_DIR = "C:/Windows/Fonts"


def font(name, size):
    for n in name:
        p = os.path.join(FONT_DIR, n)
        if os.path.exists(p):
            return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def hexagon(cx, cy, r, rot=30):
    return [(cx + r * math.cos(math.radians(rot + 60 * i)), cy + r * math.sin(math.radians(rot + 60 * i))) for i in range(6)]


def gradient(size, top, bottom):
    w, h = size
    g = Image.new("RGBA", size)
    d = ImageDraw.Draw(g)
    for y in range(h):
        t = y / max(1, h - 1)
        c = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)) + (255,)
        d.line([(0, y), (w, y)], fill=c)
    return g


def logo_mark(size=256):
    """Rounded amber hexagon with a three-cell honeycomb and a glow."""
    s = size * 4  # supersample
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    cx = cy = s / 2

    # Glow.
    glow = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    ImageDraw.Draw(glow).polygon(hexagon(cx, cy, s * 0.40), fill=AMBER + (150,))
    glow = glow.filter(ImageFilter.GaussianBlur(s * 0.05))
    img.alpha_composite(glow)

    # Gradient hexagon body.
    mask = Image.new("L", (s, s), 0)
    ImageDraw.Draw(mask).polygon(hexagon(cx, cy, s * 0.40), fill=255)
    mask = mask.filter(ImageFilter.GaussianBlur(s * 0.006))
    body = gradient((s, s), GOLD, (225, 120, 20))
    img.paste(body, (0, 0), mask)

    # Inner honeycomb: three dark cells.
    d = ImageDraw.Draw(img)
    r = s * 0.105
    gap = r * 1.85
    cells = [(cx, cy - gap * 0.55), (cx - gap * 0.8, cy + gap * 0.42), (cx + gap * 0.8, cy + gap * 0.42)]
    for (x, y) in cells:
        d.polygon(hexagon(x, y, r), fill=DARK + (255,))
    # Bright core in the top cell.
    d.polygon(hexagon(cells[0][0], cells[0][1], r * 0.45), fill=GOLD + (255,))

    # Thin highlight rim.
    d.line(hexagon(cx, cy, s * 0.40) + [hexagon(cx, cy, s * 0.40)[0]], fill=(255, 235, 170, 140), width=int(s * 0.008))
    return img.resize((size, size), Image.LANCZOS)


def wordmark(w=720, h=150, sub="H O S T   C O N T R O L   \u2022   G R O U N D E D  2"):
    s = 3
    img = Image.new("RGBA", (w * s, h * s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    big = font(["bahnschrift.ttf", "segoeuib.ttf", "arialbd.ttf"], 92 * s)
    small = font(["bahnschrift.ttf", "segoeui.ttf"], 24 * s)
    try:
        big.set_variation_by_name("Bold")
    except Exception:
        pass
    text = "HIVEMIND"
    # Letter-spaced wordmark: HIVE in white, MIND in amber.
    x = 0
    for i, ch in enumerate(text):
        col = (240, 242, 245, 255) if i < 4 else AMBER + (255,)
        d.text((x, 0), ch, font=big, fill=col)
        x += d.textlength(ch, font=big) + 6 * s
    d.text((4 * s, 108 * s), sub, font=small, fill=(163, 170, 180, 255))
    img = img.crop(img.getbbox())
    return img.resize((img.width // s, img.height // s), Image.LANCZOS)


# ---- Icons (white, 64px, drawn at 4x) -------------------------------------

W = (255, 255, 255, 255)


def icon(draw_fn, size=64):
    s = size * 4
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    draw_fn(ImageDraw.Draw(img), s)
    return img.resize((size, size), Image.LANCZOS)


def person(d, s, cx, cy, k=1.0):
    r = s * 0.13 * k
    d.ellipse([cx - r, cy - r * 2.2, cx + r, cy - r * 0.2], fill=W)
    d.pieslice([cx - r * 2.0, cy + r * 0.2, cx + r * 2.0, cy + r * 4.2], 180, 360, fill=W)


def i_players(d, s):
    person(d, s, s * 0.36, s * 0.46, 0.85)
    person(d, s, s * 0.64, s * 0.46, 0.85)
    person(d, s, s * 0.50, s * 0.52, 1.05)


def i_me(d, s):
    person(d, s, s * 0.5, s * 0.48, 1.25)


def i_party(d, s):
    d.polygon(hexagon(s / 2, s / 2, s * 0.40), outline=W, width=int(s * 0.07))
    person(d, s, s * 0.5, s * 0.5, 0.75)


def i_spawn(d, s):
    # Bug: body, head, legs.
    d.ellipse([s * 0.34, s * 0.36, s * 0.66, s * 0.82], fill=W)
    d.ellipse([s * 0.40, s * 0.18, s * 0.60, s * 0.38], fill=W)
    w = int(s * 0.05)
    for y in (0.46, 0.58, 0.70):
        d.line([(s * 0.34, s * y), (s * 0.14, s * (y - 0.08))], fill=W, width=w)
        d.line([(s * 0.66, s * y), (s * 0.86, s * (y - 0.08))], fill=W, width=w)
    d.line([(s * 0.45, s * 0.2), (s * 0.36, s * 0.06)], fill=W, width=w)
    d.line([(s * 0.55, s * 0.2), (s * 0.64, s * 0.06)], fill=W, width=w)


def i_items(d, s):
    w = int(s * 0.07)
    d.rounded_rectangle([s * 0.16, s * 0.34, s * 0.84, s * 0.84], radius=s * 0.08, outline=W, width=w)
    d.arc([s * 0.34, s * 0.14, s * 0.66, s * 0.52], 180, 360, fill=W, width=w)
    d.line([(s * 0.16, s * 0.52), (s * 0.84, s * 0.52)], fill=W, width=w)


def i_buffs(d, s):
    # Potion flask.
    w = int(s * 0.07)
    d.rectangle([s * 0.42, s * 0.12, s * 0.58, s * 0.36], outline=W, width=w)
    d.ellipse([s * 0.20, s * 0.32, s * 0.80, s * 0.90], outline=W, width=w)
    d.chord([s * 0.24, s * 0.36, s * 0.76, s * 0.86], 10, 170, fill=W)


def i_world(d, s):
    w = int(s * 0.065)
    d.ellipse([s * 0.14, s * 0.14, s * 0.86, s * 0.86], outline=W, width=w)
    d.ellipse([s * 0.34, s * 0.14, s * 0.66, s * 0.86], outline=W, width=w)
    d.line([(s * 0.14, s * 0.5), (s * 0.86, s * 0.5)], fill=W, width=w)


def i_quests(d, s):
    w = int(s * 0.07)
    d.rounded_rectangle([s * 0.2, s * 0.12, s * 0.8, s * 0.88], radius=s * 0.06, outline=W, width=w)
    for y in (0.34, 0.5, 0.66):
        d.line([(s * 0.32, s * y), (s * 0.68, s * y)], fill=W, width=w)


def i_unlocks(d, s):
    w = int(s * 0.07)
    d.rounded_rectangle([s * 0.2, s * 0.44, s * 0.8, s * 0.88], radius=s * 0.06, fill=W)
    d.arc([s * 0.3, s * 0.12, s * 0.7, s * 0.6], 180, 330, fill=W, width=w)


def i_settings(d, s):
    cx = cy = s / 2
    for k in range(8):
        a = math.radians(k * 45)
        x, y = cx + math.cos(a) * s * 0.33, cy + math.sin(a) * s * 0.33
        d.ellipse([x - s * 0.08, y - s * 0.08, x + s * 0.08, y + s * 0.08], fill=W)
    d.ellipse([cx - s * 0.30, cy - s * 0.30, cx + s * 0.30, cy + s * 0.30], fill=W)
    d.ellipse([cx - s * 0.12, cy - s * 0.12, cx + s * 0.12, cy + s * 0.12], fill=(0, 0, 0, 0))


def i_dev(d, s):
    # Code brackets: < / >
    w = int(s * 0.075)
    d.line([(s * 0.34, s * 0.28), (s * 0.14, s * 0.5), (s * 0.34, s * 0.72)], fill=W, width=w, joint="curve")
    d.line([(s * 0.66, s * 0.28), (s * 0.86, s * 0.5), (s * 0.66, s * 0.72)], fill=W, width=w, joint="curve")
    d.line([(s * 0.57, s * 0.2), (s * 0.43, s * 0.8)], fill=W, width=w)


def i_perf(d, s):
    # Speedometer: open arc, needle, hub.
    w = int(s * 0.075)
    d.arc([s * 0.12, s * 0.18, s * 0.88, s * 0.94], 150, 390, fill=W, width=w)
    cx, cy = s * 0.5, s * 0.56
    a = math.radians(-50)
    d.line([(cx, cy), (cx + math.cos(a) * s * 0.28, cy + math.sin(a) * s * 0.28)], fill=W, width=w)
    d.ellipse([cx - s * 0.07, cy - s * 0.07, cx + s * 0.07, cy + s * 0.07], fill=W)


def i_build(d, s):
    # Hammer: head and handle.
    w = int(s * 0.09)
    d.polygon([(s * 0.18, s * 0.30), (s * 0.40, s * 0.12), (s * 0.62, s * 0.34), (s * 0.40, s * 0.52)], fill=W)
    d.line([(s * 0.50, s * 0.42), (s * 0.84, s * 0.80)], fill=W, width=w)
    d.ellipse([s * 0.78, s * 0.74, s * 0.90, s * 0.86], fill=W)


def i_fg(d, s):
    # Frame generation: two overlapping frames.
    w = int(s * 0.07)
    d.rounded_rectangle([s * 0.14, s * 0.22, s * 0.62, s * 0.66], radius=s * 0.05, outline=W, width=w)
    d.rounded_rectangle([s * 0.38, s * 0.38, s * 0.86, s * 0.82], radius=s * 0.05, fill=W)


def i_ultra(d, s):
    # Star.
    cx, cy, ro, ri = s / 2, s * 0.52, s * 0.40, s * 0.17
    pts = []
    for k in range(10):
        r = ro if k % 2 == 0 else ri
        a = math.radians(-90 + 36 * k)
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    d.polygon(pts, fill=W)


def i_rt(d, s):
    # Light source with rays.
    w = int(s * 0.07)
    cx = cy = s / 2
    d.ellipse([cx - s * 0.16, cy - s * 0.16, cx + s * 0.16, cy + s * 0.16], fill=W)
    for k in range(8):
        a = math.radians(k * 45)
        d.line([(cx + math.cos(a) * s * 0.26, cy + math.sin(a) * s * 0.26),
                (cx + math.cos(a) * s * 0.40, cy + math.sin(a) * s * 0.40)], fill=W, width=w)


def i_smooth(d, s):
    # Smooth wave.
    w = int(s * 0.08)
    pts = [(s * (0.12 + 0.76 * i / 40), s * (0.5 - 0.2 * math.sin(i / 40 * 2 * math.pi))) for i in range(41)]
    d.line(pts, fill=W, width=w, joint="curve")


def i_pace(d, s):
    # Clock.
    w = int(s * 0.07)
    d.ellipse([s * 0.14, s * 0.14, s * 0.86, s * 0.86], outline=W, width=w)
    d.line([(s * 0.5, s * 0.5), (s * 0.5, s * 0.28)], fill=W, width=w)
    d.line([(s * 0.5, s * 0.5), (s * 0.66, s * 0.6)], fill=W, width=w)


def i_look(d, s):
    # Palette: a round board with three paint dots.
    d.ellipse([s * 0.12, s * 0.16, s * 0.88, s * 0.84], fill=W)
    for (x, y) in ((0.34, 0.38), (0.54, 0.30), (0.70, 0.46)):
        d.ellipse([s * (x - 0.07), s * (y - 0.07), s * (x + 0.07), s * (y + 0.07)], fill=(0, 0, 0, 0))
    d.ellipse([s * 0.30, s * 0.56, s * 0.48, s * 0.74], fill=(0, 0, 0, 0))


def i_camera(d, s):
    # Camera body, lens and viewfinder bump.
    d.rounded_rectangle([s * 0.12, s * 0.30, s * 0.88, s * 0.80], radius=s * 0.08, fill=W)
    d.rectangle([s * 0.36, s * 0.20, s * 0.60, s * 0.32], fill=W)
    d.ellipse([s * 0.34, s * 0.38, s * 0.66, s * 0.70], fill=(0, 0, 0, 0))
    d.ellipse([s * 0.42, s * 0.46, s * 0.58, s * 0.62], fill=W)


def i_profiles(d, s):
    # Stacked layers.
    w = int(s * 0.07)
    for k, y in enumerate((0.30, 0.50, 0.70)):
        pts = [(s * 0.5, s * (y - 0.14)), (s * 0.86, s * y), (s * 0.5, s * (y + 0.14)), (s * 0.14, s * y)]
        if k == 0:
            d.polygon(pts, fill=W)
        else:
            d.line([pts[3], pts[2], pts[1]], fill=W, width=w, joint="curve")


def i_dot(d, s):
    d.ellipse([s * 0.3, s * 0.3, s * 0.7, s * 0.7], fill=W)


def soft_glow(size=256):
    s = size
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    ImageDraw.Draw(img).ellipse([s * 0.2, s * 0.2, s * 0.8, s * 0.8], fill=(255, 255, 255, 200))
    return img.filter(ImageFilter.GaussianBlur(s * 0.12))


def main():
    logo_mark(256).save(os.path.join(OUT, "logo_mark.png"))
    wordmark().save(os.path.join(OUT, "logo_wordmark.png"))
    soft_glow().save(os.path.join(OUT, "glow.png"))
    icons = {
        "players": i_players, "me": i_me, "party": i_party, "spawn": i_spawn, "items": i_items,
        "buffs": i_buffs, "world": i_world, "quests": i_quests, "unlocks": i_unlocks,
        "settings": i_settings, "dev": i_dev, "build": i_build, "perf": i_perf, "dot": i_dot,
    }
    for name, fn in icons.items():
        icon(fn).save(os.path.join(OUT, f"icon_{name}.png"))
    # HIVEMIND Graphics (separate mod, same look).
    gout = os.path.join(ROOT, "HivemindGraphics", "Assets")
    os.makedirs(gout, exist_ok=True)
    logo_mark(256).save(os.path.join(gout, "logo_mark.png"))
    soft_glow().save(os.path.join(gout, "glow.png"))
    wordmark(sub="G R A P H I C S   \u2022   G R O U N D E D  2").save(os.path.join(gout, "graphics_wordmark.png"))
    for name, fn in {"perf": i_perf, "settings": i_settings, "dot": i_dot, "fg": i_fg, "ultra": i_ultra,
                     "rt": i_rt, "smooth": i_smooth, "pace": i_pace, "look": i_look, "camera": i_camera,
                     "profiles": i_profiles}.items():
        icon(fn).save(os.path.join(gout, f"icon_{name}.png"))
    # Preview sheet for the repo README.
    sheet = Image.new("RGBA", (900, 260), (20, 23, 28, 255))
    sheet.alpha_composite(logo_mark(180), (30, 40))
    wm = wordmark()
    sheet.alpha_composite(wm, (230, 130 - wm.height // 2))
    sheet.save(os.path.join(ROOT, "logo_preview.png"))
    print("wrote", sorted(os.listdir(OUT)))


if __name__ == "__main__":
    main()
