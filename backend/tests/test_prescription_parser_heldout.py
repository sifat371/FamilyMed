"""Cases written by a reviewer who had not seen the parser corpus.

Each one once produced, or guards against, an omission or a changed dose.
"""

import pytest

from app.prescriptions.parser import parse_prescription_text


def _read(text: str) -> list[tuple[str | None, str | None, str | None, int | None]]:
    return [
        (item.read_name, item.read_strength, item.raw_instruction, item.duration_days)
        for item in parse_prescription_text(text)
    ]


@pytest.mark.parametrize(
    ("text", "expected"),
    [
        # A spaced dose must not lose its first slot to the strength or a list number.
        ("Tab. Calbo-D 0 + 1 + 0", [("Calbo-D", None, "0 + 1 + 0", None)]),
        ("Tab. Losectil 20 mg\n1 + 0 + 1", [("Losectil", "20 mg", "1 + 0 + 1", None)]),
        ("Tab. Tenoren 50 mg\n১ + ০ + ০", [("Tenoren", "50 mg", "১ + ০ + ০", None)]),
        ("Bislol 2.5 0 + 0 + 1", [("Bislol", "2.5", "0 + 0 + 1", None)]),
        # An amount is not a strength and not a list number.
        (
            "Susp. Antacid Plus 2 chamoch x 3 times",
            [("Antacid Plus", None, "2 chamoch x 3 times", None)],
        ),
        (
            "Syp. Napa 120mg/5ml\n2 tsp 3 times daily",
            [("Napa", "120 mg/5 ml", "2 tsp 3 times daily", None)],
        ),
        ("Tab. Vermox 100 mg\n1 tab stat", [("Vermox", "100 mg", "1 tab stat", None)]),
        # Another medicine must not be merged into the one above it.
        (
            "Tab. Napa 500mg 1+1+1\nORS 1 sachet after each loose motion",
            [
                ("Napa", "500 mg", "1+1+1", None),
                ("ORS", None, "1 sachet after each loose motion", None),
            ],
        ),
        # A taper has no single length; weekly wording is never lost.
        (
            "Prednisolone 20 mg 2+0+0 5 days then 1+0+0 5 days",
            [("Prednisolone", "20 mg", "2+0+0 5 days then 1+0+0 5 days", None)],
        ),
        ("Tab Alendon 70 সপ্তাহে ১টি", [("Alendon", "70", "সপ্তাহে ১টি", None)]),
        (
            "Tab. Methotrexate 2.5 mg 3 tab weekly (Friday)",
            [("Methotrexate", "2.5 mg", "3 tab weekly (Friday)", None)],
        ),
        (
            "Tab. Bislol 2.5 1+0+0\nhalf tab at night",
            [("Bislol", "2.5", "1+0+0 half tab at night", None)],
        ),
        # Names, list numbers and test results.
        ("Tab. Osteocal D\n1-0-1\n2 months", [("Osteocal D", None, "1-0-1 2 months", 60)]),
        ("Eye drop Lumona 1 drop 1+0+0+1", [("Lumona", None, "1 drop 1+0+0+1", None)]),
        ("2 Tab. Ace 500 1+0+1", [("Ace", "500", "1+0+1", None)]),
        ("5 Napa 500 1+0+1", [("Napa", "500", "1+0+1", None)]),
        ("Ix: ECG, Lipid profile, HbA1c 8.2%", []),
    ],
)
def test_heldout_lines(text, expected):
    assert _read(text) == expected
