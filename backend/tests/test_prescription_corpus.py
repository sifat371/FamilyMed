"""Table-driven corpus and property tests for the on-device prescription parser.

Each expected row is (read_name, read_strength, read_form, raw_instruction, meal_relation,
duration_days). The expectations follow the rules in app/prescriptions/parser.py:

* raw_instruction is verbatim text after name and strength (whitespace collapsed only).
* Partial doses stay verbatim and are never completed.
* Weekly, monthly, alternate-day, SOS and PRN wording gives no duration.
"""

import random
import re

import pytest

from app.prescriptions.parser import MAX_MEDICINES, parse_prescription_text

Row = tuple[str | None, str | None, str | None, str | None, str, int | None]


def _shape(text: str) -> list[Row]:
    return [
        (
            item.read_name,
            item.read_strength,
            item.read_form,
            item.raw_instruction,
            item.meal_relation,
            item.duration_days,
        )
        for item in parse_prescription_text(text)
    ]


# ------------------------------------------------------------------ corpus

CORPUS: list[tuple[str, list[Row]]] = [
    # Reported failures (must stay fixed).
    (
        "4 Syp. Napa 120mg/5ml 2 tsp 3 times daily 5 days",
        [("Napa", "120 mg/5 ml", "Syrup", "2 tsp 3 times daily 5 days", "unspecified", 5)],
    ),
    (
        "Tab, Napa Extra 1+1+l 5 days",
        [("Napa Extra", None, "Tablet", "1+1+l 5 days", "unspecified", 5)],
    ),
    (
        "Cap Vitamin D3 40000 IU weekly 1 cap 8 weeks",
        [("Vitamin D3", "40000 IU", "Capsule", "weekly 1 cap 8 weeks", "unspecified", None)],
    ),
    (
        "Inj. Lantus 10 units at night",
        [("Lantus", None, "Injection", "10 units at night", "unspecified", None)],
    ),
    ("TAB.MONTAIR 10MG O+O+1", [("MONTAIR", "10 mg", "Tablet", "O+O+1", "unspecified", None)]),
    ("Tab. Bizoran 5/20 1+0+0", [("Bizoran", "5/20", "Tablet", "1+0+0", "unspecified", None)]),
    (
        "Tab Seclo 20 ভরা পেটে 1+0+0 7 দিন",
        [("Seclo", "20", "Tablet", "ভরা পেটে 1+0+0 7 দিন", "after_food", 7)],
    ),
    (
        "Tab Seclo 20 খালি পেটে 1+0+0 চলবে",
        [("Seclo", "20", "Tablet", "খালি পেটে 1+0+0 চলবে", "before_food", None)],
    ),
    # List markers, prefixes, glued and spaced text.
    (
        "1. Tab. Napa 500 mg  1+0+1  after food  for 7 days",
        [("Napa", "500 mg", "Tablet", "1+0+1 after food for 7 days", "after_food", 7)],
    ),
    ("2) Losectil 20 1+0+1", [("Losectil", "20", None, "1+0+1", "unspecified", None)]),
    ("(1) Tab Ace 5 mg 1/2+0+1/2", [("Ace", "5 mg", "Tablet", "1/2+0+1/2", "unspecified", None)]),
    ("১। Tab Napa 500 mg 1+0+1", [("Napa", "500 mg", "Tablet", "1+0+1", "unspecified", None)]),
    ("• Tab Napa 500 mg 1+0+1", [("Napa", "500 mg", "Tablet", "1+0+1", "unspecified", None)]),
    ("Tb. Ace 5mg 1+0+1", [("Ace", "5 mg", "Tablet", "1+0+1", "unspecified", None)]),
    (
        "Tab: Amoxil 500mg 1+1+1 5 days",
        [("Amoxil", "500 mg", "Tablet", "1+1+1 5 days", "unspecified", 5)],
    ),
    ("T. Ace 5 mg 1+0+0", [("Ace", "5 mg", "Tablet", "1+0+0", "unspecified", None)]),
    ("Rx\nTab Napa 500 mg 1+0+1", [("Napa", "500 mg", "Tablet", "1+0+1", "unspecified", None)]),
    ("℞ Tab Napa 500 mg 1+0+1", [("Napa", "500 mg", "Tablet", "1+0+1", "unspecified", None)]),
    ("Tab.Napa 500mg 1+0+1", [("Napa", "500 mg", "Tablet", "1+0+1", "unspecified", None)]),
    (
        "Tab Napa 500mg 1+0+1after food",
        [("Napa", "500 mg", "Tablet", "1+0+1after food", "after_food", None)],
    ),
    ("Tab Napa 500mg 1+1+l", [("Napa", "500 mg", "Tablet", "1+1+l", "unspecified", None)]),
    ("Tab Napa 500mg 1 + 0 + 1", [("Napa", "500 mg", "Tablet", "1 + 0 + 1", "unspecified", None)]),
    ("Tab Napa 500mg 1–0–1", [("Napa", "500 mg", "Tablet", "1–0–1", "unspecified", None)]),
    (
        "Tab Napa 500mg, 1+0+1, 7 days",
        [("Napa", "500 mg", "Tablet", "1+0+1, 7 days", "unspecified", 7)],
    ),
    (
        "Tab Napa 500mg 1+0+1 চলবে",
        [("Napa", "500 mg", "Tablet", "1+0+1 চলবে", "unspecified", None)],
    ),
    # Names with digits, hyphens and letters.
    (
        "Tab. Vit D3 1000 IU 1 tab daily",
        [("Vit D3", "1000 IU", "Tablet", "1 tab daily", "unspecified", None)],
    ),
    (
        "Tab Vit B12 1000 mcg 1+0+0",
        [("Vit B12", "1000 mcg", "Tablet", "1+0+0", "unspecified", None)],
    ),
    ("Tab B-Complex 1+0+1", [("B-Complex", None, "Tablet", "1+0+1", "unspecified", None)]),
    (
        "Tab Co-trimoxazole 480mg 1+0+1",
        [("Co-trimoxazole", "480 mg", "Tablet", "1+0+1", "unspecified", None)],
    ),
    ("Tab 3 Bion 1+0+1", [("3 Bion", None, "Tablet", "1+0+1", "unspecified", None)]),
    (
        "Tab Losectil 20 after food",
        [("Losectil 20", None, "Tablet", "after food", "after_food", None)],
    ),
    (
        "Maxpro MUPS 40 1+0+0 continue",
        [("Maxpro MUPS", "40", None, "1+0+0 continue", "unspecified", None)],
    ),
    ("Tab Dolo 650 1+1+1", [("Dolo", "650", "Tablet", "1+1+1", "unspecified", None)]),
    # Units, forms and strengths.
    (
        "Syp. Cofsil 5mg/5ml 1 tsp 3 times",
        [("Cofsil", "5 mg/5 ml", "Syrup", "1 tsp 3 times", "unspecified", None)],
    ),
    (
        "Oint. Betnovate 0.1% apply",
        [("Betnovate", "0.1%", "Ointment", "apply", "unspecified", None)],
    ),
    (
        "Drops Refresh Tears 1 drop 4 times daily",
        [("Refresh Tears", None, "Drops", "1 drop 4 times daily", "unspecified", None)],
    ),
    (
        "Syrup Ceclor 125mg/5ml 5ml 2 times daily",
        [("Ceclor", "125 mg/5 ml", "Syrup", "5ml 2 times daily", "unspecified", None)],
    ),
    (
        "Inj Ceftriaxone 1 gm 1+0+0",
        [("Ceftriaxone", "1 gm", "Injection", "1+0+0", "unspecified", None)],
    ),
    (
        "Tab. Paracetamol 500 mg 1+1+1+1",
        [("Paracetamol", "500 mg", "Tablet", "1+1+1+1", "unspecified", None)],
    ),
    (
        "Tab. Metformin 500 mg 1+0+1 with food",
        [("Metformin", "500 mg", "Tablet", "1+0+1 with food", "with_food", None)],
    ),
    (
        "Tab. Metformin 500 mg 1+0+1 খাবারের সাথে",
        [("Metformin", "500 mg", "Tablet", "1+0+1 খাবারের সাথে", "with_food", None)],
    ),
    (
        "Tab. Metformin 500 mg 1+0+1 before food after food",
        [
            (
                "Metformin",
                "500 mg",
                "Tablet",
                "1+0+1 before food after food",
                "unspecified",
                None,
            )
        ],
    ),
    # Frequency, timing and duration wording.
    (
        "Inj. Neulastim 6 mg once weekly",
        [("Neulastim", "6 mg", "Injection", "once weekly", "unspecified", None)],
    ),
    (
        "Inj. Depo 150 mg every 3 months",
        [("Depo", "150 mg", "Injection", "every 3 months", "unspecified", None)],
    ),
    ("Tab Napa 500mg SOS", [("Napa", "500 mg", "Tablet", "SOS", "unspecified", None)]),
    (
        "Tab Ondansetron 4mg PRN nausea",
        [("Ondansetron", "4 mg", "Tablet", "PRN nausea", "unspecified", None)],
    ),
    (
        "Tab Prednisolone 5mg alternate day 10 days",
        [("Prednisolone", "5 mg", "Tablet", "alternate day 10 days", "unspecified", None)],
    ),
    (
        "Tab Napa 500mg 1+0+1 8 weeks",
        [("Napa", "500 mg", "Tablet", "1+0+1 8 weeks", "unspecified", 56)],
    ),
    (
        "Tab Napa 500mg 1+0+1 5 days 2 weeks",
        [("Napa", "500 mg", "Tablet", "1+0+1 5 days 2 weeks", "unspecified", None)],
    ),
    (
        "Tab Napa 500mg 1+0+1 2-3 days",
        [("Napa", "500 mg", "Tablet", "1+0+1 2-3 days", "unspecified", None)],
    ),
    (
        "Tab Napa ৫০০ mg ১+০+১ ৭ দিন",
        [("Napa", "500 mg", "Tablet", "১+০+১ ৭ দিন", "unspecified", 7)],
    ),
    (
        "Tab. Napa 500mg 1+0+1 1 month",
        [("Napa", "500 mg", "Tablet", "1+0+1 1 month", "unspecified", 30)],
    ),
    # Continuation and multi-line medicines.
    (
        "Tab. Napa 500 mg\n1+0+1 after food 5 days",
        [("Napa", "500 mg", "Tablet", "1+0+1 after food 5 days", "after_food", 5)],
    ),
    (
        "2. Cap. Omeprazole 20 mg  1-0-1  before food\n1 month",
        [("Omeprazole", "20 mg", "Capsule", "1-0-1 before food 1 month", "before_food", 30)],
    ),
    (
        "Cap Omeprazole 20mg\n1+0+1\nbefore breakfast",
        [("Omeprazole", "20 mg", "Capsule", "1+0+1 before breakfast", "unspecified", None)],
    ),
    (
        "Tab. Ace 5 mg 1/2+0+1/2\nখাবার পরে ৭ দিন",
        [("Ace", "5 mg", "Tablet", "1/2+0+1/2 খাবার পরে ৭ দিন", "after_food", 7)],
    ),
    ("1+0+1 after food\n7 days", [(None, None, None, "1+0+1 after food 7 days", "after_food", 7)]),
    (
        "Tab. Napa 500 mg\nWard 12\n1+0+1",
        [
            ("Napa", "500 mg", "Tablet", None, "unspecified", None),
            (None, None, None, "1+0+1", "unspecified", None),
        ],
    ),
    # Table layouts and mixed headers.
    (
        "Sl Name Dose Freq\n1 Napa 500mg 1+0+1 7 days\n2 Seclo 20 1+0+0 5 days",
        [
            ("Napa", "500 mg", None, "1+0+1 7 days", "unspecified", 7),
            ("Seclo", "20", None, "1+0+0 5 days", "unspecified", 5),
        ],
    ),
    (
        "Medicine | Dose | Frequency | Duration\nNapa 500mg | 1+0+1 | After food | 5 days",
        [("Napa", "500 mg", None, "| 1+0+1 | After food | 5 days", "after_food", 5)],
    ),
    (
        "Dr. Rahman\nChamber: Dhaka\nRx\n1. Tab Napa 500mg 1+0+1 7 days",
        [("Napa", "500 mg", "Tablet", "1+0+1 7 days", "unspecified", 7)],
    ),
    (
        "Name: Rahim Age: 30\n℞ Tab Napa 500 mg 1+0+1",
        [("Napa", "500 mg", "Tablet", "1+0+1", "unspecified", None)],
    ),
    (
        "Tab Napa 500mg 1+0+1 Tab Seclo 20 1+0+0",
        [
            ("Napa", "500 mg", "Tablet", "1+0+1", "unspecified", None),
            ("Seclo", "20", "Tablet", "1+0+0", "unspecified", None),
        ],
    ),
    (
        "Tab Napa 500mg 1+0+1 Blood test",
        [("Napa", "500 mg", "Tablet", "1+0+1 Blood test", "unspecified", None)],
    ),
    # Non-medicine lines and exclusions.
    ("Name: Mr. Karim Uddin   Age: 45   Sex: M", []),
    ("BP 130/85 mmHg   Pulse 78", []),
    ("Address: House 12, Road 5, Mirpur 10", []),
    ("Mobile: 01712-345678", []),
    ("Advice: Plenty of water. Test: CBC, Hb 12 g/dl", []),
    ("Weight 62 kg", []),
    ("Follow up after 2 weeks", []),
    ("Date: 12/03/2026", []),
    (
        "Tab Napa 500mg 1+0+1\nAdvice: Drink water",
        [("Napa", "500 mg", "Tablet", "1+0+1", "unspecified", None)],
    ),
    (
        "Tab. Napa 500mg 1+0+1\nDx: Hypertension",
        [("Napa", "500 mg", "Tablet", "1+0+1", "unspecified", None)],
    ),
    # OCR confusions in digits and strengths.
    ("Tab Napa 5OOmg 1+O+1", [("Napa", "500 mg", "Tablet", "1+O+1", "unspecified", None)]),
    ("Tab Napa 5OO mg 1+0+1", [("Napa", "500 mg", "Tablet", "1+0+1", "unspecified", None)]),
    # Lines without a dosage-form prefix.
    ("Napa 500 mg 1+0+1", [("Napa", "500 mg", None, "1+0+1", "unspecified", None)]),
    (
        "Napa 1+0+1 খাবার আগে ৭ দিন",
        [(("Napa"), None, None, "1+0+1 খাবার আগে ৭ দিন", "before_food", 7)],
    ),
    ("Ace 5 mg", [("Ace", "5 mg", None, None, "unspecified", None)]),
    ("Tab. 500 mg 1+0+1", [(None, "500 mg", "Tablet", "1+0+1", "unspecified", None)]),
    ("Tab 1+0+1", [(None, None, "Tablet", "1+0+1", "unspecified", None)]),
    ("Paracetamol", []),
]


@pytest.mark.parametrize(
    ("text", "expected"), CORPUS, ids=[f"case{i:02d}" for i in range(len(CORPUS))]
)
def test_corpus_exact_output(text, expected):
    assert _shape(text) == expected


def test_corpus_has_at_least_sixty_cases():
    assert len(CORPUS) >= 60


# --------------------------------------------------------------- properties


def _collapse(value: str) -> str:
    return " ".join(value.split())


def test_instruction_is_verbatim_substring_of_raw_text():
    for text, _ in CORPUS:
        for item in parse_prescription_text(text):
            if item.raw_instruction is None:
                continue
            assert _collapse(item.raw_instruction) in _collapse(item.raw_text), (text, item)


_MED_HINT = re.compile(
    r"\d\s*\+|\d+\s*(?:mg|ml|mcg|gm|iu)\b|\b(?:tab|cap|syp|syrup|inj|drops?)\b"
    r"|\bdays?\b|\bweeks?\b|\bfood\b|খাবার|পেটে|দিন",
    re.IGNORECASE,
)


def test_every_evidence_line_is_covered_by_some_raw_text():
    for text, expected in CORPUS:
        if not expected:
            continue  # non-medicine input: label and hint words there are not medicine evidence
        items = parse_prescription_text(text)
        covered: set[str] = set()
        for item in items:
            covered.update(item.raw_text.split())
        for line in text.splitlines():
            if not _MED_HINT.search(line):
                continue
            tokens = line.split()
            missing = [token for token in tokens if token not in covered]
            assert not missing, (text, line, missing)


def test_no_item_is_emitted_without_a_raw_text():
    for text, _ in CORPUS:
        for item in parse_prescription_text(text):
            assert item.raw_text.strip()


_NAMES = [
    "Napa",
    "Napa Extra",
    "Vitamin D3",
    "B-Complex",
    "3 Bion",
    "Losectil",
    "Maxpro MUPS",
    "Co-trimoxazole",
]
_STRENGTHS = ["500mg", "10 mg", "0.1%", "40000 IU", "5mg/5ml"]
_PREFIXES = ["", "1. ", "2) ", "(3) ", "৪। ", "• ", "Tab. ", "TAB.", "Cap ", "Syp. "]
_INSTRUCTIONS = [
    "1+0+1",
    "O+O+1",
    "1+1+l",
    "1-0-1",
    "1 + 0 + 1",
    "1+0+1 after food",
    "1+0+1 খাবার পরে",
    "2 tsp 3 times daily",
    "5 days",
    "8 weeks",
    "weekly",
    "at night",
    "১+০+১ ৭ দিন",
    "SOS",
    "1+0+1 চলবে",
    "1+0+1 before food 7 days",
]


def test_generated_medicine_lines_keep_instruction_verbatim():
    rng = random.Random(20261223)
    for _ in range(300):
        prefix = rng.choice(_PREFIXES)
        name = rng.choice(_NAMES)
        if not prefix and name.startswith("3 "):
            # A bare leading "3" is a list number, so the same line also reads as numbered.
            continue
        strength = rng.choice(_STRENGTHS)
        instruction = rng.choice(_INSTRUCTIONS)
        line = f"{prefix}{name} {strength} {instruction}"
        items = parse_prescription_text(line)
        assert len(items) == 1, (line, items)
        item = items[0]
        assert item.read_name == name, line
        assert item.raw_instruction == _collapse(instruction), line


def test_random_noise_never_raises_and_respects_the_cap():
    rng = random.Random(7)
    alphabet = "abcdefgTabCapmgml0123456789+-/.:|()%ওপেটখাবার \n\t"
    for _ in range(400):
        text = "".join(rng.choice(alphabet) for _ in range(rng.randint(0, 300)))
        items = parse_prescription_text(text)
        assert len(items) <= MAX_MEDICINES
        for item in items:
            assert item.raw_text.strip()


def test_cap_of_forty_medicines_holds_for_a_long_prescription():
    text = "\n".join(f"{n}. Tab. Drug{n} 10 mg 1+0+1" for n in range(1, 120))
    assert len(parse_prescription_text(text)) == MAX_MEDICINES
