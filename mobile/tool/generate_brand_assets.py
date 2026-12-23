#!/usr/bin/env python3
"""Generate every FamilyMed logo file: a capsule family whose parents lean
together into a heart around their child.

Run:  python3 mobile/tool/generate_brand_assets.py
Needs Pillow, Google Chrome (headless, draws the SVGs) and the Ubuntu and Noto
Sans Bengali fonts. Outputs are committed; re-run only when the brand changes.
"""
import io
import pathlib
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor

from PIL import Image

NAME = ("Family", "Med")
TEAL, INK, MINT, CORAL = "#176B63", "#123F3A", "#A5E8D3", "#F0694F"

REPO = pathlib.Path(__file__).resolve().parents[2]
RES = REPO / "mobile/android/app/src/main/res"
BRAND = REPO / "docs/brand"
STORE = REPO / "docs/release/assets"

GRADIENTS = {
    "bg": ("#22917F", "#0E524B"), "white": ("#FFFFFF", "#F1F8F5"), "mint": ("#A5E8D3", "#5CC4A9"),
    "coral": ("#FF9C82", "#F0694F"), "sun": ("#FFD978", "#FFB53C"), "cream": ("#FFF7EA", "#FFECD6"),
}
DEFS = "<defs>" + "".join(
    f'<linearGradient id="{k}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{a}"/>'
    f'<stop offset="1" stop-color="{b}"/></linearGradient>' for k, (a, b) in GRADIENTS.items()
) + ('<filter id="s" x="-30%" y="-30%" width="160%" height="160%"><feDropShadow dx="0" dy="8" '
     'stdDeviation="8" flood-color="#052b27" flood-opacity=".26"/></filter></defs>')

# centre x, centre y, width, height, tilt, face height, face size
RIGHT = (334, 248, 158, 292, 42, -68, 22)
LEFT = (178, 248, 158, 292, -42, -68, 22)
CHILD = (256, 330, 96, 138, 0, -21, 14)


def face(y, s, tilt, happy):
    eyes = (
        f'<path d="M{-s * 1.55} {y}q{s * .55} {-s * .85} {s * 1.1} 0M{s * .45} {y}q{s * .55} {-s * .85} {s * 1.1} 0" '
        f'fill="none" stroke="{INK}" stroke-width="{s * .42}" stroke-linecap="round"/>' if happy else
        "".join(f'<circle cx="{x * s}" cy="{y}" r="{s * .44}" fill="{INK}"/>'
                f'<circle cx="{x * s + s * .14}" cy="{y - s * .15}" r="{s * .14}" fill="#fff"/>' for x in (-1, 1)))
    cheeks = "".join(f'<ellipse cx="{x * s}" cy="{y + s * .9}" rx="{s * .46}" ry="{s * .3}" fill="#FF8E7A" opacity=".75"/>'
                     for x in (-1.75, 1.75))
    return (f'<g transform="rotate({-tilt} 0 {y})">{eyes}{cheeks}<path d="M{-s * .6} {y + s * .75}q{s * .6} {s * .78} {s * 1.2} 0" '
            f'fill="none" stroke="{INK}" stroke-width="{s * .34}" stroke-linecap="round"/></g>')


def person(spec, top, bottom, key, happy=False):
    cx, cy, w, h, tilt, fy, fs = spec
    x, y = -w / 2, -h / 2
    return f'''<g filter="url(#s)"><g transform="translate({cx} {cy}) rotate({tilt})">
<clipPath id="{key}"><rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{w / 2}"/></clipPath>
<g clip-path="url(#{key})"><rect x="{x}" y="{y}" width="{w}" height="{h}" fill="url(#{top})"/>
<rect x="{x}" y="0" width="{w}" height="{h / 2}" fill="url(#{bottom})"/><rect x="{x}" y="-1" width="{w}" height="{w * .045}" fill="{INK}" opacity=".13"/></g>
{face(fy, fs, tilt, happy)}</g></g>'''


def family():
    return (DEFS + person(RIGHT, "cream", "coral", "cr", happy=True)
            + person(LEFT, "white", "mint", "cl") + person(CHILD, "white", "sun", "cc"))


def outline(spec, fill, grow=0):
    cx, cy, w, h, tilt = spec[:5]
    w, h = w + grow * 2, h + grow * 2
    return (f'<rect transform="translate({cx} {cy}) rotate({tilt})" x="{-w / 2}" y="{-h / 2}" '
            f'width="{w}" height="{h}" rx="{w / 2}" fill="{fill}"/>')


def silhouette(colour, gap=13):
    """One-colour version for themed icons; gaps are real holes."""
    full = '<rect width="512" height="512" fill="#fff"/>'
    return (f'<mask id="a">{full}{outline(LEFT, "#000", gap)}{outline(CHILD, "#000", gap)}</mask>'
            f'<mask id="b">{full}{outline(CHILD, "#000", gap)}</mask>'
            f'<g mask="url(#a)">{outline(RIGHT, colour)}</g><g mask="url(#b)">{outline(LEFT, colour)}</g>{outline(CHILD, colour)}')


def svg(w, h, body, view=None):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" '
            f'viewBox="{view or f"0 0 {w} {h}"}">{body}</svg>\n')


def framed(body, scale, background=None, radius=0):
    """Scale the artwork (centre 256,248) inside a 512 square."""
    bg = f'<rect width="512" height="512" rx="{radius}" fill="url(#bg)"/>' if background else ""
    return svg(512, 512, (DEFS if background else "") + bg
               + f'<g transform="translate(256 256) scale({scale}) translate(-256 -256)">{body}</g>')


def render(source, w, h):
    with tempfile.TemporaryDirectory() as tmp:
        page, shot = pathlib.Path(tmp, "p.html"), pathlib.Path(tmp, "s.png")
        page.write_text(f'<meta charset="utf-8"><style>*{{margin:0}}svg{{display:block}}</style>{source}')
        subprocess.run(
            ["google-chrome", "--headless=new", "--disable-gpu", "--hide-scrollbars",
             f"--user-data-dir={tmp}/c", "--default-background-color=00000000",
             "--force-device-scale-factor=2", f"--window-size={max(w, 600)},{h + 100}",
             f"--screenshot={shot}", page.as_uri()],
            check=True, capture_output=True)
        return Image.open(io.BytesIO(shot.read_bytes())).convert("RGBA").crop((0, 0, w * 2, h * 2))


def words(x, y, size, first, second):
    return (f'<text x="{x}" y="{y}" font-family="Ubuntu" font-weight="700" font-size="{size}" fill="{first}">'
            f'{NAME[0]}<tspan fill="{second}">{NAME[1]}</tspan></text>')


def main():
    art = family()
    lockup = lambda a, b: svg(720, 200, f'<g transform="translate(110 100) scale(.44) translate(-256 -252)">{art}</g>'
                              + words(228, 131, 88, a, b))
    vectors = {
        "logo_mark.svg": framed(art, 1.12),
        "logo_mono.svg": framed(silhouette(INK), 1.12),
        "app_icon.svg": framed(art, 0.9, True, 118),
        "logo_horizontal.svg": lockup(TEAL, CORAL),
        "logo_horizontal_on_dark.svg": lockup("#FFFFFF", MINT),
    }
    BRAND.mkdir(parents=True, exist_ok=True)
    for name, source in vectors.items():
        (BRAND / name).write_text(source)
    feature = svg(1024, 500, f'''{DEFS}<rect width="1024" height="500" fill="url(#bg)"/>
<circle cx="930" cy="40" r="220" fill="#fff" opacity=".05"/><circle cx="215" cy="250" r="205" fill="#fff" opacity=".08"/>
<g transform="translate(215 250) scale(.86) translate(-256 -252)">{art}</g>{words(462, 238, 88, "#fff", MINT)}
<text x="466" y="298" font-family="Ubuntu" font-size="26" fill="#FFF7EA">Medicine reminders for the people you love</text>
<text x="466" y="350" font-family="Noto Sans Bengali" font-size="28" fill="{MINT}">প্রিয়জনের ওষুধ, ঠিক সময়ে</text>''')

    legacy = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    nodpi = RES / "drawable-nodpi"
    # (svg, w, h, [(size, path)], opaque)
    jobs = [
        (vectors["app_icon.svg"], 512, 512, [((p, p), RES / f"mipmap-{d}/ic_launcher.png") for d, p in legacy.items()], False),
        # Adaptive layers are a 108dp canvas; the art stays inside the 66dp safe zone.
        (framed(art, 0.64), 512, 512, [((432, 432), nodpi / "ic_launcher_foreground.png")], False),
        (framed(silhouette("#fff"), 0.64), 512, 512, [((432, 432), nodpi / "ic_launcher_monochrome.png")], False),
        (framed(art, 1.0), 512, 512, [((432, 432), nodpi / "splash_logo.png")], False),
        # Android 12+ shows only the middle circle (2/3 of the width) of its splash icon.
        (framed(art, 0.6), 512, 512, [((864, 864), nodpi / "splash_icon.png")], False),
        (vectors["logo_mark.svg"], 512, 512, [((768, 768), REPO / "mobile/assets/brand/logo_mark.png")], False),
        (framed(art, 0.9, True), 512, 512, [((512, 512), STORE / "store_icon_512.png")], True),
        (feature, 1024, 500, [((1024, 500), STORE / "feature_graphic_1024x500.png")], True),
        (vectors["logo_horizontal.svg"], 720, 200, [((1440, 400), BRAND / "logo_horizontal.png")], False),
        (vectors["logo_horizontal_on_dark.svg"], 720, 200, [((1440, 400), BRAND / "logo_horizontal_on_dark.png")], False),
    ]
    with ThreadPoolExecutor(3) as pool:
        images = pool.map(lambda j: render(j[0], j[1], j[2]), jobs)
        for (_, _, _, outputs, opaque), image in zip(jobs, images):
            for size, path in outputs:
                path.parent.mkdir(parents=True, exist_ok=True)
                out = image.resize(size, Image.LANCZOS)
                (out.convert("RGB") if opaque else out).save(path, optimize=True)
                print("wrote", path.relative_to(REPO))


if __name__ == "__main__":
    main()
