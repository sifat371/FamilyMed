#!/usr/bin/env python3
"""Generate FamilyMed brand PNGs: launcher (legacy + adaptive), monochrome
layer, splash logo and Play store graphics.

Run from anywhere:  python3 mobile/tool/generate_brand_assets.py
Requires Pillow (pip install pillow). Outputs are committed; re-run only when
the brand changes.

Colours follow the Figma frames: deep teal green, cream background.
"""
import math
import os
from PIL import Image, ImageDraw, ImageFont

GREEN = (26, 107, 98, 255)        # #1A6B62
CREAM = (251, 246, 238, 255)      # #FBF6EE
WHITE = (255, 255, 255, 255)
CLEAR = (0, 0, 0, 0)
SS = 4                             # supersampling factor for smooth edges

HERE = os.path.dirname(os.path.abspath(__file__))
MOBILE = os.path.dirname(HERE)
RES = os.path.join(MOBILE, "android", "app", "src", "main", "res")
STORE = os.path.join(os.path.dirname(os.path.dirname(MOBILE)), "docs", "release", "assets")
if not os.path.isdir(os.path.join(os.path.dirname(os.path.dirname(MOBILE)), "docs")):
    STORE = os.path.join(MOBILE, "..", "docs", "release", "assets")


def heart_points(cx, cy, size, samples=360):
    """Classic parametric heart, scaled so its width is `size` pixels."""
    pts = []
    for i in range(samples):
        t = 2 * math.pi * i / samples
        x = 16 * math.sin(t) ** 3
        y = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
        pts.append((x, -y))  # screen y grows downward
    scale = size / 32.0
    # Heart spans roughly -17..12 vertically; centre the bounding box on cy.
    mid_y = (max(p[1] for p in pts) + min(p[1] for p in pts)) / 2
    return [(cx + x * scale, cy + (y - mid_y) * scale) for x, y in pts]


def draw_heart(canvas_size, heart_size, colour, background=None):
    big = canvas_size * SS
    img = Image.new("RGBA", (big, big), background or CLEAR)
    d = ImageDraw.Draw(img)
    d.polygon(heart_points(big / 2, big / 2, heart_size * SS), fill=colour)
    return img.resize((canvas_size, canvas_size), Image.LANCZOS)


def save(img, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, optimize=True)
    print("wrote", os.path.relpath(path, os.path.dirname(MOBILE)))


def rounded_square(size, fill, radius_ratio=0.22):
    big = size * SS
    img = Image.new("RGBA", (big, big), CLEAR)
    ImageDraw.Draw(img).rounded_rectangle(
        (0, 0, big - 1, big - 1), radius=int(big * radius_ratio), fill=fill
    )
    return img.resize((size, size), Image.LANCZOS)


def legacy_launcher(size):
    base = rounded_square(size, CREAM)
    heart = draw_heart(size, size * 0.56, GREEN)
    base.alpha_composite(heart)
    return base


def main():
    # Legacy (pre-API 26) launcher icons.
    legacy = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    for density, px in legacy.items():
        save(legacy_launcher(px), os.path.join(RES, f"mipmap-{density}", "ic_launcher.png"))

    # Adaptive layers: 108dp canvas; the heart stays inside the 66dp safe zone.
    adaptive_px = 432
    save(draw_heart(adaptive_px, adaptive_px * 0.36, GREEN),
         os.path.join(RES, "drawable-nodpi", "ic_launcher_foreground.png"))
    save(draw_heart(adaptive_px, adaptive_px * 0.36, WHITE),
         os.path.join(RES, "drawable-nodpi", "ic_launcher_monochrome.png"))

    # Splash logo (centred on the cream launch background).
    splash = draw_heart(288, 150, GREEN)
    save(splash, os.path.join(RES, "drawable-nodpi", "splash_logo.png"))

    # Notification small icon is a vector (ic_stat_familymed.xml); nothing here.

    # Play store graphics.
    store_icon = rounded_square(512, CREAM, 0.0)
    store_icon.alpha_composite(draw_heart(512, 300, GREEN))
    save(store_icon, os.path.join(STORE, "store_icon_512.png"))

    feature = Image.new("RGBA", (1024, 500), GREEN)
    feature.alpha_composite(draw_heart(500, 210, CREAM).crop((0, 0, 500, 500)), (60, 0))
    try:
        font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 96)
        sub = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 40)
    except OSError:
        font = ImageFont.load_default()
        sub = ImageFont.load_default()
    draw = ImageDraw.Draw(feature)
    draw.text((560, 170), "FamilyMed", font=font, fill=CREAM)
    draw.text((560, 300), "Medication care for the people you love.", font=sub, fill=CREAM)
    save(feature, os.path.join(STORE, "feature_graphic_1024x500.png"))


if __name__ == "__main__":
    main()
