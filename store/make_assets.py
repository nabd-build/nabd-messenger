#!/usr/bin/env python3
"""Draws the Nabd mark and the store graphics from one geometry.

The mark is a heartbeat line: the app is named for a pulse, and the line is the
only thing in it. Everything here is generated, so the launcher icon, the store
icon and the feature graphic can never drift apart.

Run from the repository root:

    python3 store/make_assets.py

Writes:
    store/icon-512.png                 Play listing icon (512x512, 32-bit)
    store/feature-1024x500-ar.png      feature graphic, Arabic
    store/feature-1024x500-en.png      feature graphic, English
    app/android/app/src/main/res/mipmap-*/ic_launcher.png   legacy launcher
    app/android/app/src/main/res/drawable/ic_launcher_foreground.xml
    app/android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml
    app/android/app/src/main/res/values/colors.xml
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "app" / "android" / "app" / "src" / "main" / "res"
STORE = ROOT / "store"

TEAL = (14, 124, 107)        # the app's seed colour
TEAL_DARK = (9, 78, 67)
TEAL_LIGHT = (18, 145, 124)
WHITE = (255, 255, 255)

# The pulse, in a 0..1 box: baseline at 0.5, a small dip, a tall spike, a deep
# trough, then back to the baseline.
PULSE = [
    (0.00, 0.50),
    (0.28, 0.50),
    (0.36, 0.61),
    (0.455, 0.19),
    (0.555, 0.81),
    (0.645, 0.50),
    (1.00, 0.50),
]

AR_FONT = "/usr/share/fonts/truetype/noto/NotoKufiArabic-Black.ttf"
AR_FONT_MED = "/usr/share/fonts/truetype/noto/NotoKufiArabic-Medium.ttf"
LAT_FONT = "/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf"
LAT_FONT_MED = "/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf"


def pulse_points(x0, y0, w, h):
    """Absolute points for the pulse inside a box. Callers pass supersampled boxes."""
    return [(x0 + px * w, y0 + py * h) for px, py in PULSE]


def draw_pulse(draw, pts, width, fill):
    draw.line(pts, fill=fill, width=width, joint="curve")
    r = width / 2.0
    for x, y in (pts[0], pts[-1]):
        draw.ellipse([x - r, y - r, x + r, y + r], fill=fill)


def rounded_bg(size, radius_ratio=0.22):
    s = size * 4
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, s - 1, s - 1], radius=int(s * radius_ratio), fill=TEAL)
    # a soft diagonal light so the flat colour does not look like a placeholder
    grad = Image.new("L", (s, s), 0)
    gd = ImageDraw.Draw(grad)
    for i in range(s):
        gd.line([(0, i), (i, 0)], fill=int(26 * (1 - i / s)))
    img = Image.composite(Image.new("RGBA", (s, s), WHITE + (255,)), img, grad)
    return img


def launcher_png(size):
    img = rounded_bg(size)
    s = img.size[0]
    d = ImageDraw.Draw(img)
    mark_w = s * 0.62
    x0 = (s - mark_w) / 2
    y0 = s * 0.19
    h = s * 0.62
    draw_pulse(d, pulse_points(x0, y0, mark_w, h), int(s * 0.058), WHITE)
    return img.resize((size, size), Image.LANCZOS)


def store_icon(size=512):
    """Play wants the icon to fill its square; the store rounds the corners."""
    s = size * 4
    img = Image.new("RGBA", (s, s), TEAL + (255,))
    grad = Image.new("L", (s, s), 0)
    gd = ImageDraw.Draw(grad)
    for i in range(s):
        gd.line([(0, i), (i, 0)], fill=int(30 * (1 - i / s)))
    img = Image.composite(Image.new("RGBA", (s, s), WHITE + (255,)), img, grad)
    d = ImageDraw.Draw(img)
    mark_w = s * 0.58
    x0 = (s - mark_w) / 2
    y0 = s * 0.21
    h = s * 0.58
    draw_pulse(d, pulse_points(x0, y0, mark_w, h), int(s * 0.052), WHITE)
    return img.resize((size, size), Image.LANCZOS)


def feature(lang):
    W, H = 1024, 500
    ss = 2
    img = Image.new("RGB", (W * ss, H * ss), TEAL_DARK)
    # diagonal gradient
    grad = Image.new("RGB", (W * ss, H * ss))
    gd = ImageDraw.Draw(grad)
    steps = W * ss + H * ss
    for i in range(steps):
        t = i / steps
        c = tuple(int(TEAL_DARK[k] + (TEAL_LIGHT[k] - TEAL_DARK[k]) * t) for k in range(3))
        gd.line([(i, 0), (0, i)], fill=c)
    img = Image.blend(img, grad, 0.85)

    # the mark, big and quiet, on the left
    overlay = Image.new("RGBA", img.size, (0, 0, 0, 0))
    od = ImageDraw.Draw(overlay)
    mark_w = 470 * ss
    draw_pulse(
        od,
        pulse_points(64 * ss, 190 * ss, mark_w, 150 * ss),
        int(26 * ss),
        WHITE + (46,),
    )
    img = Image.alpha_composite(img.convert("RGBA"), overlay).convert("RGB")

    d = ImageDraw.Draw(img)
    x = 596 * ss

    if lang == "ar":
        lines = [
            ("نبض", ImageFont.truetype(AR_FONT, 128 * ss), WHITE, 30 * ss, "rtl", "ar"),
            ("Nabd", ImageFont.truetype(LAT_FONT, 40 * ss), (235, 250, 247), 34 * ss, None, None),
            ("بلا رقم هاتف، بلا إيميل", ImageFont.truetype(AR_FONT_MED, 27 * ss),
             (222, 243, 239), 0, "rtl", "ar"),
        ]
    else:
        lines = [
            ("Nabd", ImageFont.truetype(LAT_FONT, 92 * ss), WHITE, 26 * ss, None, None),
            ("نبض", ImageFont.truetype(AR_FONT, 52 * ss), (232, 249, 245), 40 * ss, "rtl", "ar"),
            ("No phone number. No email.", ImageFont.truetype(LAT_FONT_MED, 26 * ss),
             (222, 243, 239), 0, None, None),
        ]

    # stack the lines from their measured ink boxes, then centre the block
    heights = []
    for text, font, _fill, gap, direction, language in lines:
        box = d.textbbox((0, 0), text, font=font, direction=direction, language=language)
        heights.append(box[3] - box[1] + gap)
    total = sum(heights) - lines[-1][3]
    y = (H * ss - total) / 2
    for (text, font, fill, gap, direction, language), h in zip(lines, heights):
        box = d.textbbox((0, 0), text, font=font, direction=direction, language=language)
        d.text((x - box[0], y - box[1]), text, font=font, fill=fill,
               direction=direction, language=language)
        y += h

    return img.resize((W, H), Image.LANCZOS)


def vector_foreground():
    """The same pulse as a VectorDrawable, in a 108dp adaptive-icon canvas."""
    w = 80.0
    x0 = (108 - w) / 2
    y0 = 20.0
    h = 68.0
    pts = [(round(x0 + px * w, 2), round(y0 + py * h, 2)) for px, py in PULSE]
    path = "M " + " L ".join(f"{x:g},{y:g}" for x, y in pts)
    return f"""<?xml version="1.0" encoding="utf-8"?>
<!-- The Nabd pulse, drawn in the adaptive-icon foreground layer. Generated by
     store/make_assets.py; edit the geometry there, not here. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:pathData="{path}"
        android:strokeColor="#FFFFFFFF"
        android:strokeWidth="6.5"
        android:strokeLineCap="round"
        android:strokeLineJoin="round" />
</vector>
"""


ADAPTIVE = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
</adaptive-icon>
"""

COLORS = """<?xml version="1.0" encoding="utf-8"?>
<resources>
    <!-- The app's seed colour, used as the adaptive launcher icon background. -->
    <color name="ic_launcher_background">#0E7C6B</color>
</resources>
"""


def main():
    STORE.mkdir(exist_ok=True)

    icon = store_icon(512)
    icon.save(STORE / "icon-512.png", optimize=True)

    for lang in ("ar", "en"):
        feature(lang).save(STORE / f"feature-1024x500-{lang}.png", optimize=True)

    for density, size in (
        ("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192),
    ):
        out = RES / f"mipmap-{density}" / "ic_launcher.png"
        out.parent.mkdir(parents=True, exist_ok=True)
        launcher_png(size).save(out, optimize=True)

    (RES / "drawable" / "ic_launcher_foreground.xml").write_text(vector_foreground())
    d = RES / "mipmap-anydpi-v26"
    d.mkdir(parents=True, exist_ok=True)
    (d / "ic_launcher.xml").write_text(ADAPTIVE)
    (RES / "values" / "colors.xml").write_text(COLORS)

    for p in [STORE / "icon-512.png", STORE / "feature-1024x500-ar.png",
              STORE / "feature-1024x500-en.png"]:
        im = Image.open(p)
        print(f"{p.relative_to(ROOT)}  {im.size[0]}x{im.size[1]} {im.mode} "
              f"{p.stat().st_size} bytes")


if __name__ == "__main__":
    main()
