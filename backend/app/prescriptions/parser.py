"""On-device prescription text parser (pure; no I/O).

Turns noisy ML Kit OCR lines from Bangladeshi prescriptions into medicine lines.
Rules, in order of importance:

* Never guess. Unknown fields stay ``None`` / ``"unspecified"``.
* A bare number is kept as read; no unit is invented.
* Patient, vitals, diagnosis, test and address lines never become medicines.
* An instruction that OCR printed on the following line is attached to the
  medicine above it. Any other line closes the open medicine.

The parser only reads text. Matching against the medicine list and confidence
are decided later, so this module has no database or network dependency.
"""

from __future__ import annotations

import re
import unicodedata
from dataclasses import dataclass, field

MAX_MEDICINES = 40
MEAL_VALUES = ("before_food", "after_food", "with_food", "unspecified")

_BANGLA_DIGITS = str.maketrans("০১২৩৪৫৬৭৮৯", "0123456789")
_LETTER = re.compile(r"[^\W\d_]|[\u0980-\u09FF]")

# (printed-form pattern, canonical form). Expanding "Tab." to "Tablet" is the
# standard reading of the abbreviation; it does not guess the medicine.
_FORM_PATTERNS: tuple[tuple[str, str], ...] = (
    (r"tab(?:let)?s?|ট্যাবলেট|ট্যাব", "Tablet"),
    (r"cap(?:sule)?s?|ক্যাপসুল|ক্যাপ", "Capsule"),
    (r"syr(?:up)?|syp|সিরাপ", "Syrup"),
    (r"inj(?:ection)?|ইনজেকশন", "Injection"),
    (r"drops?|drp|ড্রপ", "Drops"),
    (r"susp(?:ension)?|সাসপেনশন", "Suspension"),
    (r"oint(?:ment)?|মলম", "Ointment"),
    (r"cream|ক্রিম", "Cream"),
    (r"gel|জেল", "Gel"),
    (r"sach(?:et)?", "Sachet"),
    (r"neb(?:ule)?", "Nebule"),
    (r"supp(?:ository)?", "Suppository"),
    (r"powder|pwd|পাউডার", "Powder"),
    (r"lotion|লোশন", "Lotion"),
)
_FORM_RE = re.compile(
    r"^(?:(?:\d{1,2}|[ivx]{1,4})[.)]\s*|[-*•·]\s*)?"
    r"(?P<form>" + "|".join(f"(?:{p})" for p, _ in _FORM_PATTERNS) + r")"
    r"(?=[\s.:\-]|$)\.?\s*",
    re.IGNORECASE,
)
_RX_PREFIX = re.compile(r"^(?:rx|℞)[\s:.\-]*", re.IGNORECASE)
_NUMBERING = re.compile(r"^\s*(?:\d{1,2}|[ivx]{1,4})[.)]\s+", re.IGNORECASE)

# First word names a non-medicine field. Only checked when a line has no
# dosage-form prefix, so "Tab. ..." is never discarded by this list.
_LABEL_RE = re.compile(
    r"^\W*(?:name|patient|pt|age|sex|gender|address|addr|phone|mobile|mob|cell|contact|"
    r"date|dob|bp|b\.p|pulse|temp|temperature|wt|weight|ht|height|bmi|spo2|o2|rbs|fbs|"
    r"sugar|hb|cbc|test|tests|investigation|investigations|diagnosis|dx|complaint|c/o|"
    r"chief|advice|follow|next|visit|reg|mr|mrs|ms|id|doctor|dr|chamber|hospital|clinic|"
    r"bmdc|prescription|medicine|medicines|note|notes|signature|total|fee|fees|bill|amount|"
    r"ref|referred|pharmacy|received|serial|sl|ward|bed|result|"
    r"নাম|রোগী|বয়স|ঠিকানা|মোবাইল|ফোন|তারিখ|রোগ|পরীক্ষা|রক্ত|ওজন|প্রেশার|বিপি|"
    r"জ্বর|নিদান|পরামর্শ|ডাক্তার|চেম্বার|ফি|মোট)\b",
    re.IGNORECASE,
)
# Words and units that mark a test, vital or advice line even when it has a number.
_NON_MEDICINE_WORDS = re.compile(
    r"\b(?:test|tests|investigation|cbc|hemoglobin|haemoglobin|creatinine|urine|blood|"
    r"sugar|glucose|cholesterol|report|advice|diet|exercise|follow)\b",
    re.IGNORECASE,
)
_NON_MEDICINE_UNITS = re.compile(
    r"\b(?:mmhg|mmol|bpm|kg|cm|celsius|fahrenheit)\b|g/dl|mg/dl|/cumm|/ul|/mm|/min|°|℃",
    re.IGNORECASE,
)

_STRENGTH_RE = re.compile(
    r"(?<![\d.])(?P<num>\d+(?:\.\d+)?)\s*"
    r"(?P<unit>mg|mcg|µg|ug|gm|g|ml|iu|%)"
    r"(?:\s*/\s*(?P<vol>\d+(?:\.\d+)?)?\s*(?P<vunit>ml|mg|gm|g)\b)?"
    r"(?![a-z/%])",
    re.IGNORECASE,
)

_HALF_WORDS = frozenset({"1/2", "half", "হাফ", "আধা"})
_DOSE_TERM = r"(?:\d+(?:\.\d+)?|1/2|half|হাফ|আধা)"
_DOSE_RE = re.compile(
    rf"(?<![\d./])(?P<dose>{_DOSE_TERM}(?:\s*[+\-–]\s*{_DOSE_TERM}){{1,3}})(?![\d/])",
    re.IGNORECASE,
)
_HALF_PHRASE_RE = re.compile(
    r"(?<![\w.])(?:half|হাফ|আধা|1/2)(?:\s*(?:tab(?:let)?|cap|টা|টি|ট্যাব))?",
    re.IGNORECASE,
)

_MEAL_BEFORE = re.compile(
    r"before\s+(?:the\s+)?(?:food|meals?|breakfast|lunch|dinner|eating)|empty\s+stomach|"
    r"খাবার(?:ের)?\s*(?:আগে|পূর্বে|পুর্বে)",
    re.IGNORECASE,
)
_MEAL_AFTER = re.compile(
    r"after\s+(?:the\s+)?(?:food|meals?|breakfast|lunch|dinner|eating)|"
    r"খাবার(?:ের)?\s*(?:পরে|পর|পরেই)",
    re.IGNORECASE,
)
_MEAL_WITH = re.compile(
    r"with\s+(?:the\s+)?(?:food|meals?)|খাবার(?:ের)?\s*(?:সাথে|সঙ্গে|সাথেই|সঙ্গেই)",
    re.IGNORECASE,
)
_MEAL_ANY = re.compile(
    f"{_MEAL_BEFORE.pattern}|{_MEAL_AFTER.pattern}|{_MEAL_WITH.pattern}", re.IGNORECASE
)

_DURATION_EN = re.compile(
    r"(?<![\d.\-–])(?P<n>\d{1,4})\s*(?P<unit>days?|d|weeks?|wks?|months?|mon)\b",
    re.IGNORECASE,
)
_DURATION_BN = re.compile(r"(?<![\d.\-–])(?P<n>\d{1,4})\s*(?P<unit>দিন|দিনের|সপ্তাহ|সপ্তাহের|মাস|মাসের)")
_DAYS_PER_UNIT = {
    "day": 1,
    "days": 1,
    "d": 1,
    "week": 7,
    "weeks": 7,
    "wk": 7,
    "wks": 7,
    "month": 30,
    "months": 30,
    "mon": 30,
    "দিন": 1,
    "দিনের": 1,
    "সপ্তাহ": 7,
    "সপ্তাহের": 7,
    "মাস": 30,
    "মাসের": 30,
}
_MAX_DURATION_DAYS = 3650

# Words that end a medicine name and belong to the instruction instead.
_INSTRUCTION_WORDS = frozenset(
    {
        "after",
        "before",
        "with",
        "for",
        "daily",
        "day",
        "days",
        "night",
        "morning",
        "noon",
        "take",
        "times",
        "once",
        "twice",
        "thrice",
        "at",
        "and",
        "food",
        "meal",
        "meals",
        "bedtime",
        "empty",
        "stomach",
        "week",
        "weeks",
        "month",
        "months",
        "খাবার",
        "খাবারের",
        "দিন",
        "সকালে",
        "সকাল",
        "দুপুরে",
        "দুপুর",
        "রাতে",
        "রাত",
        "বিকেলে",
        "বিকাল",
        "সাথে",
        "সঙ্গে",
        "আগে",
        "পরে",
        "পর",
        "মাস",
        "সপ্তাহ",
    }
)
# Words allowed in an instruction-only continuation line.
_CONTINUATION_WORDS = _INSTRUCTION_WORDS | frozenset(
    {
        "tab",
        "tabs",
        "tablet",
        "tablets",
        "cap",
        "capsule",
        "capsules",
        "x",
        "pc",
        "পিস",
        "টা",
        "টি",
        "বার",
    }
)
# A number followed by one of these is a count or duration, not a strength.
_BARE_STRENGTH_BLOCKERS = re.compile(
    r"^(?:tab|tabs|tablet|tablets|cap|caps|times|x|পিস|টা|টি|বার|"
    r"day|days|d|week|weeks|month|months|mon|দিন|সপ্তাহ|মাস|am|pm)$",
    re.IGNORECASE,
)


@dataclass
class ParsedMedicine:
    raw_text: str
    read_name: str | None = None
    read_strength: str | None = None
    read_form: str | None = None
    raw_instruction: str | None = None
    meal_relation: str = "unspecified"
    duration_days: int | None = None
    _instruction_parts: list[str] = field(default_factory=list, repr=False)


def normalize_text(text: str) -> str:
    """Reading form: NFC, ASCII digits for Bangla numerals, single spaces."""
    text = unicodedata.normalize("NFC", text).replace("\u00a0", " ").replace("\u200b", "")
    text = text.translate(_BANGLA_DIGITS).replace("½", "1/2")
    return re.sub(r"[ \t]+", " ", text).strip()


def _has_letters(value: str) -> bool:
    return _LETTER.search(value) is not None


def _is_label_line(line: str) -> bool:
    return bool(
        _LABEL_RE.match(line)
        or _NON_MEDICINE_WORDS.search(line)
        or _NON_MEDICINE_UNITS.search(line)
    )


def _strength_text(match: re.Match[str]) -> str:
    unit = match.group("unit")
    text = f"{match.group('num')}{unit}" if unit == "%" else f"{match.group('num')} {unit}"
    if match.group("vunit"):
        vol = match.group("vol") or ""
        text += f"/{vol} {match.group('vunit')}" if vol else f"/{match.group('vunit')}"
    return text


def _find_dose(line: str) -> tuple[tuple[int, int] | None, str | None]:
    for match in _DOSE_RE.finditer(line):
        dose = match.group("dose")
        terms = re.split(r"\s*[+\-–]\s*", dose)
        dashed = "-" in dose or "–" in dose
        if dashed and len(terms) < 3:
            # "2-3" with two parts is a range such as "2-3 days", not a dose.
            continue
        if any(term not in _HALF_WORDS and float(term) > 4 for term in terms):
            continue
        return (match.start(), match.end()), re.sub(r"\s+", "", dose)
    return None, None


def _find_duration(line: str) -> tuple[int | None, str | None]:
    best: tuple[int, int, str] | None = None
    for pattern in (_DURATION_EN, _DURATION_BN):
        for match in pattern.finditer(line):
            days = int(match.group("n")) * _DAYS_PER_UNIT[match.group("unit").lower()]
            if days <= 0 or days > _MAX_DURATION_DAYS:
                continue
            if best is None or match.start() < best[0]:
                best = (match.start(), days, match.group(0))
    return (best[1], best[2]) if best else (None, None)


def _find_meal(line: str) -> str | None:
    found = set()
    if _MEAL_BEFORE.search(line):
        found.add("before_food")
    if _MEAL_AFTER.search(line):
        found.add("after_food")
    if _MEAL_WITH.search(line):
        found.add("with_food")
    return found.pop() if len(found) == 1 else None


def _find_half(line: str) -> str | None:
    match = _HALF_PHRASE_RE.search(line)
    return match.group(0).strip() if match else None


def _has_instruction(line: str) -> bool:
    return bool(
        _find_dose(line)[1]
        or _find_meal(line)
        or _MEAL_ANY.search(line)
        or _find_duration(line)[0] is not None
        or _find_half(line)
    )


def _strip_form(line: str) -> tuple[str, str | None]:
    """Remove "Rx", numbering and the dosage-form prefix; return (rest, canonical form)."""
    remainder = _RX_PREFIX.sub("", line, count=1)
    match = _FORM_RE.match(remainder)
    if match is None:
        return remainder, None
    printed = match.group("form")
    canonical = next(
        (
            canon
            for pattern, canon in _FORM_PATTERNS
            if re.fullmatch(pattern, printed, flags=re.IGNORECASE)
        ),
        None,
    )
    return remainder[match.end() :], canonical


def _read_name(rest: str) -> str | None:
    """Leading words that look like a name; stops at digits, symbols or instruction words."""
    tokens: list[str] = []
    for raw_token in rest.split():
        token = raw_token.strip(".,;:()[]")
        if not token:
            continue
        if any(ch.isdigit() or ch in "+/%" for ch in token):
            break
        if token.lower() in _INSTRUCTION_WORDS or token in _INSTRUCTION_WORDS:
            break
        if not _has_letters(token):
            break
        tokens.append(token)
        if len(tokens) == 6:
            break
    name = " ".join(tokens).strip(" -")
    if len(re.findall(r"[^\W\d_]|[\u0980-\u09FF]", name)) < 3:
        return None
    if _NON_MEDICINE_WORDS.search(name) or _LABEL_RE.match(name):
        return None
    return name[:180]


def _bare_strength(rest: str, name: str | None, dose_span: tuple[int, int] | None) -> str | None:
    """A bare number after the name, kept exactly as read. Never invents a unit."""
    if name is None:
        return None
    start = rest.find(name) + len(name)
    for match in re.finditer(r"(?<![\w./+\-–])(\d+(?:\.\d+)?)(?![\w./+\-–%])", rest[start:]):
        absolute = start + match.start()
        if dose_span and dose_span[0] <= absolute < dose_span[1]:
            continue
        following = re.match(r"\s*(\S+)", rest[start + match.end() :])
        if following and _BARE_STRENGTH_BLOCKERS.match(following.group(1)):
            continue
        if match.group(1).strip("0.") == "":
            continue
        return match.group(1)
    return None


def _continuation_only(line: str) -> bool:
    """True when the line has no name: only instruction words, digits and symbols."""
    stripped = _DOSE_RE.sub(" ", line)
    stripped = _STRENGTH_RE.sub(" ", stripped)
    stripped = _DURATION_EN.sub(" ", stripped)
    stripped = _DURATION_BN.sub(" ", stripped)
    stripped = _MEAL_ANY.sub(" ", stripped)
    stripped = _HALF_PHRASE_RE.sub(" ", stripped)
    for raw_token in re.split(r"[\s,;]+", stripped):
        token = raw_token.strip(".:()[]-+/")
        if not token or not _has_letters(token):
            continue
        if token.lower() in _CONTINUATION_WORDS or token in _CONTINUATION_WORDS:
            continue
        return False
    return True


def _is_continuation(line: str) -> bool:
    return _has_instruction(line) and _continuation_only(line) and not _is_label_line(line)


def _apply_instruction(medicine: ParsedMedicine, text: str) -> None:
    """Collect dose, meal and duration from a line that belongs to ``medicine``."""
    _, dose = _find_dose(text)
    if dose is None:
        dose = _find_half(text)
    if dose:
        medicine._instruction_parts.append(dose)
    meal = _find_meal(text)
    if meal is not None and medicine.meal_relation == "unspecified":
        medicine.meal_relation = meal
    phrase = _MEAL_ANY.search(text)
    if phrase:
        medicine._instruction_parts.append(phrase.group(0))
    days, duration_text = _find_duration(text)
    if days is not None and medicine.duration_days is None:
        medicine.duration_days = days
    if duration_text:
        medicine._instruction_parts.append(duration_text)


def _start_medicine(line: str, raw_line: str) -> ParsedMedicine | None:
    rest, form = _strip_form(line)
    numbered = _NUMBERING.match(line) is not None
    if form is None and _is_label_line(rest):
        return None

    strength_match = _STRENGTH_RE.search(rest)
    name = _read_name(rest)
    dose_span, _ = _find_dose(rest)
    signal = strength_match is not None or dose_span is not None

    if form is None:
        # Without a dosage-form prefix a line must be numbered, or carry a unit
        # strength or dose; a bare word or a number alone is never a medicine.
        if not numbered and not signal:
            return None
        if name is None and not (numbered and strength_match is not None):
            # A nameless line must be a numbered entry with a strength. A bare dose
            # such as "1+0+1 after food" is an instruction and never a medicine.
            return None

    strength = _strength_text(strength_match) if strength_match else None
    if strength is None:
        strength = _bare_strength(rest, name, dose_span)

    medicine = ParsedMedicine(
        raw_text=raw_line.strip(),
        read_name=name,
        read_strength=strength,
        read_form=form,
    )
    _apply_instruction(medicine, rest)
    return medicine


def _finish(medicine: ParsedMedicine) -> ParsedMedicine:
    seen: list[str] = []
    for part in medicine._instruction_parts:
        if part and part not in seen:
            seen.append(part)
    medicine.raw_instruction = " ".join(seen) if seen else None
    medicine._instruction_parts = []
    return medicine


def parse_prescription_text(text: str) -> list[ParsedMedicine]:
    """Parse OCR text into medicine lines (at most ``MAX_MEDICINES``)."""
    medicines: list[ParsedMedicine] = []
    current: ParsedMedicine | None = None
    for raw_line in (text or "").splitlines():
        line = normalize_text(raw_line)
        if not line:
            continue
        if current is not None and _is_continuation(line):
            current.raw_text = f"{current.raw_text}\n{raw_line.strip()}"
            _apply_instruction(current, line)
            continue
        started = _start_medicine(line, raw_line)
        if started is not None:
            if len(medicines) >= MAX_MEDICINES:
                break
            medicines.append(started)
            current = started
            continue
        # Any other line (label, address, vitals, or noise) closes the open medicine.
        current = None
    return [_finish(item) for item in medicines]
