"""Make made-up prescriptions with exact known answers, to measure the reader.

No real person, doctor or prescription is in them. Handwriting comes from fonts, which is easier
than a real doctor's hand: a good score here is necessary, not sufficient.

    uv run --project backend --with numpy python ai/reading/make_set.py OUT_DIR [NAME [PER_STYLE]]

Writes OUT_DIR/{tune,test}/NNN.jpg and truth.json. The two halves share no handwriting font and no
medicine brand. With NAME, one new unseen set is written to OUT_DIR/NAME instead, using every hand
and brand. Needs google-chrome (for correct Bangla shaping) and OUT_DIR/fonts.
"""

from __future__ import annotations

import csv
import gzip
import html
import io
import json
import random
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from functools import partial
from pathlib import Path

import numpy as np
from PIL import Image, ImageEnhance, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
MEDICINES = ROOT / "backend/app/medications/data/bd_medicines_v1.csv.gz"
STYLES = ("printed-en", "printed-bn", "hand-en", "hand-bn")
PER_STYLE = 12
HANDS = {
    "tune": ["Caveat", "HomemadeApple", "NothingYouCouldDo", "Zeyada"],
    "test": ["ReenieBeanie", "CedarvilleCursive", "LaBelleAurore", "MrDeHaviland"],
}
BANGLA_HANDS = {"tune": ["Galada", "Likhan"], "test": ["Mina", "Akaash"]}
ALL_HANDS = HANDS["tune"] + HANDS["test"]
ALL_BANGLA_HANDS = BANGLA_HANDS["tune"] + BANGLA_HANDS["test"]
FORMS = {
    "Tablet": "Tab.",
    "Capsule": "Cap.",
    "Syrup": "Syp.",
    "Cream": "Cream",
}
# Often prescribed; the rest is drawn from the whole list so that rare names are tested too.
COMMON = """Napa|Seclo|Losectil|Sergel|Monas|Fexo|Bizoran|Comet|Osartil|Ecosprin|Ace|Maxpro|Pantonix
Montair|Rivotril|Camlodin|Amdocal|Zimax|Cef-3|Ciprocin|Filmet|Tofen|Alatrol|Neotack|Finix|Rolac
Betaloc|Angilock|Atova|Lipicon|Thyrox|Linatab|Galvus|Secrin|Moxacil|Tory|Clopid|Tenoloc|Bislol
Deflacort|Xinc|Calbo-D|Neuro-B|Algin|Omidon|Motigut|Flexi|Naprosyn|Azithrocin""".replace(
    "\n", "|"
).split("|")
DOSES = ["1+0+1", "1+0+0", "0+0+1", "1+1+1", "0+1+0", "1/2+0+1/2", "2+0+2", "1+0+2"]
SPOONS = ["1+0+1", "1+1+1", "2+2+2"]
DAYS = [3, 5, 7, 10, 14, 15, 21, 30, 60, 90]
NOTES = ["C/C: Fever, cough", "BP: 130/85 mmHg", "Pulse: 82/min", "D/D: Viral fever", "Wt: 62 kg"]
TESTS = ["CBC", "S. Creatinine", "RBS", "HbA1c", "ECG", "USG of W/A", "Lipid profile", "TSH"]
ADVICE_EN = ["Drink plenty of water", "Take rest", "Avoid oily food"]
ADVICE_BN = ["প্রচুর পানি পান করবেন", "বিশ্রাম নিবেন", "তেল জাতীয় খাবার কম খাবেন"]
BN = str.maketrans("0123456789", "০১২৩৪৫৬৭৮৯")


def load_rows() -> dict[str, list[dict]]:
    with gzip.open(MEDICINES, "rt", encoding="utf-8") as handle:
        rows = [
            r
            for r in csv.DictReader(handle)
            if r["dosage_form"] in FORMS and r["strength"] and len(r["strength"]) <= 14
        ]
    brands: dict[str, list[dict]] = {}
    for row in rows:
        brands.setdefault(row["brand_name"], []).append(row)
    return brands


def medicine(rng: random.Random, row: dict, bangla: bool) -> tuple[dict, str, str]:
    form = row["dosage_form"]
    dose = rng.choice(SPOONS if form == "Syrup" else DOSES) if form != "Cream" else None
    days = rng.choice(DAYS) if rng.random() < 0.85 else None
    meal = rng.choice(["before_food", "after_food", "unspecified"]) if dose else "unspecified"
    strength = row["strength"]
    shown = strength
    if strength.endswith(" mg") and rng.random() < 0.5:
        shown = strength.removesuffix(" mg")  # doctors often leave the unit out
    parts = [dose or ("Apply twice daily" if not bangla else "দিনে ২ বার লাগাবেন")]
    if bangla:
        if dose:
            parts[0] = dose.translate(BN)
        parts += {"before_food": ["খাবার আগে"], "after_food": ["খাবার পরে"]}.get(meal, [])
        parts += [f"{days} দিন".translate(BN)] if days else ["চলবে"]
    else:
        parts += {"before_food": ["before meal"], "after_food": ["after meal"]}.get(meal, [])
        parts += [f"{days} days"] if days else ["continue"]
    truth = {
        "brand": row["brand_name"],
        "strength": strength,
        "form": form,
        "dose": dose,
        "meal": meal,
        "days": days,
    }
    return truth, f"{FORMS[form]} {row['brand_name']} {shown}", " — ".join(parts)


def page(rng: random.Random, half: str, style: str, fonts: Path, lines, bangla: bool) -> str:
    hand = style.startswith("hand")
    latin = rng.choice(HANDS.get(half, ALL_HANDS)) if hand else rng.choice(["DejaVu Sans", "Liberation Serif"])
    bengali = rng.choice(BANGLA_HANDS.get(half, ALL_BANGLA_HANDS)) if hand else "Noto Sans Bengali"
    faces = "".join(
        f"@font-face{{font-family:'{p.stem}';src:url('{p.as_uri()}')}}" for p in fonts.glob("*.ttf")
    )
    size = rng.randint(34, 44) if hand else rng.randint(21, 26)
    items = ""
    for number, (first, second) in enumerate(lines, start=1):
        tilt = rng.uniform(-1.6, 1.6) if hand else 0
        shift = rng.randint(0, 24) if hand else 0
        gap = rng.randint(14, 34)
        items += (
            f"<div style='margin:{gap}px 0 0 {shift}px;transform:rotate({tilt:.2f}deg)'>"
            f"{number}. {html.escape(first)}<div style='margin-left:46px'>{html.escape(second)}"
            "</div></div>"
        )
    left = "<br>".join(rng.sample(NOTES, 3) + ["Adv:"] + rng.sample(TESTS, 3))
    advice = "<br>".join(rng.sample(ADVICE_BN if bangla else ADVICE_EN, 2))
    ink = rng.choice(["#15223f", "#1d2f86", "#222"]) if hand else "#111"
    paper = rng.choice(["#fff", "#fbf8ef", "#f3f6fb"])
    return f"""<meta charset=utf-8><style>{faces}
    body{{margin:0;width:1000px;height:1400px;background:{paper};font:18px 'DejaVu Sans'}}
    .hand{{font-family:'{latin}','{bengali}','Noto Sans Bengali';font-size:{size}px;color:{ink};
      line-height:1.35}}
    </style><div style="padding:36px 44px 12px;border-bottom:3px solid #357">
    <b style="font-size:27px">Dr. Sample {rng.choice(['Rahman', 'Akter', 'Hossain'])}</b><br>
    MBBS, FCPS (Medicine) &nbsp; Test Clinic, Dhaka<br>
    Name: Test Patient &nbsp;&nbsp; Age: {rng.randint(20, 80)} &nbsp;&nbsp; Date: 12/11/2026</div>
    <div style="display:flex"><div class=hand style="width:250px;padding:24px 12px 0 30px;
      height:1100px;border-right:2px solid #bbb;font-size:{int(size * 0.68)}px">{left}</div>
    <div class=hand style="padding:14px 10px 0 26px;flex:1"><b style="font:34px serif">℞</b>{items}
    <div style="margin-top:44px;font-size:{int(size * 0.8)}px">{advice}</div></div></div>"""


def photograph(rng: random.Random, image: Image.Image) -> Image.Image:
    """Turn a clean page into something like a phone photo."""
    background = tuple(rng.randint(70, 150) for _ in range(3))
    w, h = image.size
    canvas = Image.new("RGB", (w + 120, h + 120), background)
    canvas.paste(image, (60, 60))
    j = lambda: rng.randint(-26, 26)  # noqa: E731
    W, H = canvas.size
    quad = (j(), j(), j(), H + j(), W + j(), H + j(), W + j(), j())
    canvas = canvas.transform((W, H), Image.Transform.QUAD, quad, Image.Resampling.BICUBIC,
                              fillcolor=background)
    canvas = canvas.rotate(rng.uniform(-3, 3), Image.Resampling.BICUBIC, fillcolor=background)
    pixels = np.asarray(canvas).astype(np.float32)
    yy, xx = np.mgrid[0:H, 0:W]
    slope = (xx / W) * rng.uniform(-0.3, 0.3) + (yy / H) * rng.uniform(-0.3, 0.3)
    noise = np.random.default_rng(rng.randint(0, 2**31)).normal(0, rng.uniform(2, 8), pixels.shape)
    pixels = np.clip(pixels * (0.95 + slope)[..., None] + noise, 0, 255).astype(np.uint8)
    photo = Image.fromarray(pixels).filter(ImageFilter.GaussianBlur(rng.uniform(0.2, 1.1)))
    return ImageEnhance.Contrast(photo).enhance(rng.uniform(0.8, 1.1))


def make_page(index: int, half: str, folder: Path, fonts: Path, brands, often, rare) -> dict:
    rng = random.Random(f"{half}-{index}")
    style = STYLES[index % len(STYLES)]
    bangla = style.endswith("bn")
    chosen: dict[str, None] = {}
    while len(chosen) < rng.randint(3, 6):
        chosen[rng.choice(often if rng.random() < 0.6 else rare)] = None
    made = [medicine(rng, rng.choice(brands[name]), bangla) for name in chosen]
    source = page(rng, half, style, fonts, [m[1:] for m in made], bangla)
    with tempfile.TemporaryDirectory() as tmp:
        (Path(tmp) / "p.html").write_text(source, encoding="utf-8")
        subprocess.run(
            ["google-chrome", "--headless=new", "--disable-gpu", "--hide-scrollbars",
             "--allow-file-access-from-files", f"--user-data-dir={tmp}/profile",
             "--window-size=1000,1400", "--virtual-time-budget=3000",
             f"--screenshot={tmp}/p.png", f"file://{tmp}/p.html"],
            check=True, capture_output=True, timeout=90,
        )
        clean = Image.open(io.BytesIO((Path(tmp) / "p.png").read_bytes())).convert("RGB")
    name = f"{index:03d}.jpg"
    photograph(rng, clean).save(folder / name, quality=rng.randint(70, 92))
    return {"image": name, "style": style, "medicines": [m[0] for m in made]}


def main() -> None:
    out = Path(sys.argv[1])
    brands = load_rows()
    names = sorted(brands)
    random.Random(7).shuffle(names)
    common = [c for c in COMMON if c in brands]
    pools = {
        "tune": (common[::2], names[: len(names) // 2]),
        "test": (common[1::2], names[len(names) // 2 :]),
    }
    per_style = PER_STYLE
    if len(sys.argv) > 2:
        if sys.argv[2] in pools:
            sys.exit("Choose a new name, so that an old set is never overwritten.")
        pools = {sys.argv[2]: (common, names)}
        per_style = int(sys.argv[3]) if len(sys.argv) > 3 else PER_STYLE
    for half, (often, rare) in pools.items():
        rare = [n for n in rare if n not in common]
        folder = out / half
        folder.mkdir(parents=True, exist_ok=True)
        make = partial(
            make_page, half=half, folder=folder, fonts=out / "fonts", brands=brands, often=often,
            rare=rare,
        )
        with ThreadPoolExecutor(4) as pool:  # most of the time goes to waiting for Chrome
            truth = list(pool.map(make, range(per_style * len(STYLES))))
        (folder / "truth.json").write_text(json.dumps(truth, ensure_ascii=False, indent=1))
        print(half, len(truth), "pages", sum(len(t["medicines"]) for t in truth), "medicines")


if __name__ == "__main__":
    main()
