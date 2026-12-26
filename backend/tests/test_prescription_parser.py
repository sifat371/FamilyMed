from app.prescriptions.parser import normalize_text, parse_prescription_text


def _one(text: str):
    items = parse_prescription_text(text)
    assert len(items) == 1, items
    return items[0]


def test_form_prefix_strength_dose_and_duration_are_read():
    item = _one("1. Tab. Napa 500 mg  1+0+1  after food  for 7 days")
    assert item.read_name == "Napa"
    assert item.read_strength == "500 mg"
    assert item.read_form == "Tablet"
    assert item.raw_instruction == "1+0+1 after food for 7 days"
    assert item.meal_relation == "after_food"
    assert item.duration_days == 7


def test_capsule_before_food_with_one_month_on_next_line_is_attached():
    items = parse_prescription_text("2. Cap. Omeprazole 20 mg  1-0-1  before food\n1 month")
    assert len(items) == 1
    item = items[0]
    assert item.read_form == "Capsule"
    assert item.meal_relation == "before_food"
    assert item.duration_days == 30
    assert "1 month" in item.raw_text


def test_volume_strength_is_kept_as_printed_ratio():
    item = _one("Syp. Cofsil 5mg/5ml  1 tsp 3 times")
    assert item.read_strength == "5 mg/5 ml"
    assert item.read_form == "Syrup"


def test_percent_strength_has_no_space():
    item = _one("Oint. Betnovate 0.1%  apply")
    assert item.read_strength == "0.1%"
    assert item.read_form == "Ointment"


def test_bare_number_stays_as_read_and_is_not_given_a_unit():
    item = _one("4. Tab Seclo 20   0+0+1   রাতে")
    assert item.read_name == "Seclo"
    assert item.read_strength == "20"
    assert item.raw_instruction == "0+0+1 রাতে"
    assert item.meal_relation == "unspecified"


def test_bangla_digits_and_bangla_meal_and_duration():
    item = _one("Napa 1+0+1 খাবার আগে ৭ দিন")
    assert item.read_name == "Napa"
    assert item.raw_instruction == "1+0+1 খাবার আগে ৭ দিন"
    assert item.meal_relation == "before_food"
    assert item.duration_days == 7


def test_bangla_after_food_on_continuation_line():
    items = parse_prescription_text("Tab. Ace 5 mg 1/2+0+1/2\nখাবার পরে ৭ দিন")
    assert len(items) == 1
    assert items[0].meal_relation == "after_food"
    assert items[0].duration_days == 7
    assert items[0].raw_instruction.startswith("1/2+0+1/2")


def test_half_tablet_pattern_and_four_slot_pattern():
    assert _one("Tab. Ace 5 mg 1/2+0+1/2").raw_instruction == "1/2+0+1/2"
    assert _one("Tab. Paracetamol 500 mg 1+1+1+1").raw_instruction == "1+1+1+1"


def test_with_food_phrase_is_recognised():
    assert _one("Tab. Metformin 500 mg 1+0+1 with food").meal_relation == "with_food"
    assert _one("Tab. Metformin 500 mg 1+0+1 খাবারের সাথে").meal_relation == "with_food"


def test_conflicting_meal_phrases_stay_unspecified():
    item = _one("Tab. Metformin 500 mg 1+0+1 before food after food")
    assert item.meal_relation == "unspecified"


def test_unknown_fields_stay_null_rather_than_guessed():
    item = _one("Tab. Xyz 1+0+1")
    assert item.read_strength is None
    assert item.duration_days is None
    assert item.meal_relation == "unspecified"


def test_patient_vitals_diagnosis_and_tests_never_become_medicines():
    text = """Rx
Name: Mr. Karim Uddin   Age: 45   Sex: M
Date: 12/03/2026   BP: 130/85 mmHg   Pulse: 78
Dx: Hypertension
Mr. Karim Uddin 45 years
Address: House 12, Road 5, Mirpur 10
Phone: 01712-345678
Advice: Plenty of water. Test: CBC, Hb 12 g/dl
Blood sugar 5.5 mmol/L
Weight 62 kg
"""
    assert parse_prescription_text(text) == []


def test_medicines_are_found_among_noise_and_only_real_lines_are_taken():
    text = """Name: Rahima Begum
Dx: Diabetes
1. Tab. Metformin 500 mg 1+0+1 after food 30 days
Test: HbA1c 7.2 %
2. Tab. Gliclazide 80 mg 1+0+0 before food
Follow up after 2 weeks
"""
    names = [item.read_name for item in parse_prescription_text(text)]
    assert names == ["Metformin", "Gliclazide"]


def test_medicine_without_a_legible_name_is_kept_with_no_name():
    item = _one("Tab. 500 mg 1+0+1")
    assert item.read_name is None
    assert item.read_form == "Tablet"
    assert item.read_strength == "500 mg"


def test_range_is_kept_verbatim_and_is_not_read_as_a_duration():
    item = _one("Tab. Amoxil 500 mg 2-3 days")
    assert item.raw_instruction == "2-3 days"
    assert item.duration_days is None


def test_dose_line_without_a_name_is_kept_as_unreadable_not_dropped():
    items = parse_prescription_text("1+0+1 after food\n7 days")
    assert len(items) == 1
    assert items[0].read_name is None
    assert items[0].raw_instruction == "1+0+1 after food 7 days"
    assert items[0].duration_days == 7


def test_non_instruction_line_closes_the_open_medicine():
    text = "Tab. Napa 500 mg\nWard 12\n1+0+1"
    items = parse_prescription_text(text)
    assert [item.read_name for item in items] == ["Napa", None]
    assert items[0].raw_instruction is None
    assert items[1].raw_instruction == "1+0+1"


def test_max_medicines_is_enforced():
    text = "\n".join(f"{n}. Tab. Drug{n} 10 mg 1+0+1" for n in range(1, 60))
    assert len(parse_prescription_text(text)) == 40


def test_empty_and_whitespace_input_returns_nothing():
    assert parse_prescription_text("") == []
    assert parse_prescription_text("   \n\t\n") == []
    assert parse_prescription_text(None) == []  # type: ignore[arg-type]


def test_normalize_text_converts_bangla_digits_and_nbsp():
    assert normalize_text("৭ দিন\u00a0পরে") == "7 দিন পরে"


def test_a_badly_read_handwritten_page():
    """Rows from the on-device reader. Names stay as read; the user picks the right one."""
    text = "\n".join(
        [
            "Dr. A. Example",
            "MBBS, BCS (Health), MCPS (Medicine)",
            "02 JAN FCPS (Medicine)",
            "Assistant Professor (Medicine)",
            "Medicine Specialist",
            "Mobile No :01700-000000, 01700-000001 Medical College & Hospital",
            "Fever",
            ".Talo. Filmet ro",
            "tot0",
            "Tal · Lose clil 20",
            "Ticamet-F HFA Inhaler (125/250)",
            "Azmasol HFA inhaier",
            "Xoo nagal pr",
            "2",
            "XQFUEAR",
        ]
    )
    assert [
        (m.read_name, m.read_strength, m.read_form, m.raw_instruction)
        for m in parse_prescription_text(text)
    ] == [
        ("Filmet ro", None, "Tablet", None),
        ("Lose clil 20", None, "Tablet", None),
        ("Ticamet-F", None, "Inhaler", "(125/250)"),
        ("Azmasol", None, "Inhaler", None),
    ]


def test_form_after_the_name_is_read_with_its_strength():
    [spray] = parse_prescription_text("Flunaz Nasal Spray 50 mcg 2 puffs daily")
    assert (spray.read_name, spray.read_strength, spray.read_form, spray.raw_instruction) == (
        "Flunaz",
        "50 mcg",
        "Nasal Spray",
        "2 puffs daily",
    )


def test_advice_about_inhalers_and_misread_marks_are_not_medicines():
    for line in (
        "Use inhaler with spacer",
        "Rinse mouth after inhaler",
        "Steam inhaler",
        "Tk. Five hundred",
        "Tel. Popular Hospital",
        "Total: Five hundred",
        "Take rest",
    ):
        assert parse_prescription_text(line) == [], line
