"""On-device prescription text parser (pure; no I/O).

Contract with the rest of the app:

* ``raw_instruction`` is every token after the name and strength, verbatim from OCR
  (only whitespace is collapsed). Nothing is dropped, reordered or normalised there.
  Digit normalisation happens only in derived fields (``meal_relation``, ``duration_days``).
* A partial or unclear dose is never emitted as a complete dose: it stays verbatim.
* No silent omission: a line with evidence of a medicine (dosage-form prefix, strength
  unit, dose pattern, frequency word) becomes an item, even when its name is unreadable.
* Patient, vitals, test, advice, address and phone lines are never medicines, unless the
  line has a dosage-form prefix.
* Unknown fields stay ``None`` / ``"unspecified"``. Nothing is guessed.
"""

from __future__ import annotations

import re
import unicodedata
from dataclasses import dataclass, field

MAX_MEDICINES = 40
MEAL_VALUES = ("before_food", "after_food", "with_food", "unspecified")

_BANGLA_DIGITS = str.maketrans("০১২৩৪৫৬৭৮৯", "0123456789")
_LETTER = re.compile(r"[^\W\d_]|[\u0980-\u09FF]")
_CONFUSABLE = str.maketrans({"O": "0", "o": "0", "l": "1", "I": "1", "S": "5"})

# ----------------------------------------------------------------- token patterns

_FORM_TOKEN = re.compile(
    r"^(?P<form>tablets?|tabs?|tb|t|capsules?|caps?|syrup|syr|syp|injection|inj|"
    r"drops?|drp|suspension|susp|ointment|oint|cream|gel|sachet|sach|nebule|neb|"
    r"suppository|supp|powder|pwd|lotion|ট্যাবলেট|ট্যাব|ক্যাপসুল|ক্যাপ|সিরাপ|ইনজেকশন|"
    r"ড্রপ|মলম|জেল)(?:[.,:;]+|$)(?P<rest>.*)$",
    re.IGNORECASE,
)
# A handwritten "Tab." is often read as "Tal" or "Talo". Only at the start of a line, with
# its mark, and before a word: "Tk." and "Tel." must never match.
_MISREAD_TAB = re.compile(
    r"^[\s.•·\-*]*t[ao](?:b|l|h|k|lb|lo|bo|ls|bs)\s*[.·•:]+\s*(?=[A-Za-z]{3})", re.IGNORECASE
)
# Forms printed after the name: "Ticamet-F HFA Inhaler", "Flunaz Nasal Spray".
_TRAILING_FORM = re.compile(r"^(?:(?P<inhaler>inha[a-z]{1,2}er)|(?P<spray>spray))s?[.,:]*$", re.I)
_FORM_QUALIFIERS = frozenset({"hfa", "cfc", "nasal", "oral", "metered", "dose"})
_RX = re.compile(r"^(?:rx|℞)[.:]?$", re.IGNORECASE)
_LIST_MARK = re.compile(r"^(?:\(?\d{1,2}[.)।:]?\)?|[•·\-*])$")
_MERGED_NUMBER = re.compile(r"\s+(?=\(?\d{1,2}[.)]\s*[A-Za-z\u0980-\u09FF])")
_GLUED_STRENGTH = re.compile(
    r"(?<=[A-Za-z\u0980-\u09FF])(?=\d+(?:\.\d+)?(?:mg|mcg|µg|ug|gm|g|iu|ml)(?![A-Za-z]))",
    re.IGNORECASE,
)
_GLUED_DOSE = re.compile(r"(mg|mcg|µg|ug|gm|g|iu|ml|%)(?=\d+[+\-])", re.IGNORECASE)

_UNITS = r"mg|mcg|µg|ug|gm|g|iu|%"
_UNIT_TOKEN = re.compile(
    rf"^(?P<num>\d+(?:\.\d+)?)(?P<unit>{_UNITS})"
    rf"(?:/(?P<vol>\d+(?:\.\d+)?)?(?P<vunit>ml|mg|gm|g|l))?$",
    re.IGNORECASE,
)
_UNIT_RATIO_HEAD = re.compile(
    rf"^(?P<num>\d+(?:\.\d+)?)(?P<unit>{_UNITS})/(?P<vol>\d+(?:\.\d+)?)?$", re.IGNORECASE
)
_VOLUME_UNIT = re.compile(r"^(?:ml|mg|gm|g|l)$", re.IGNORECASE)
_NUM = re.compile(r"^\d+(?:\.\d+)?$")
_UNIT_WORD = re.compile(rf"^(?:{_UNITS})$", re.IGNORECASE)
_COMBO = re.compile(r"^\d{1,4}(?:\.\d+)?/\d{1,4}(?:\.\d+)?$")
_HALF_DOSE = re.compile(r"^(?:1/2|½)$")

_DOSE_TERM = r"[0-9]|1/2"
_DOSE_PLUS = re.compile(rf"^(?:{_DOSE_TERM})(?:\+(?:{_DOSE_TERM})){{1,3}}$")
_DOSE_DASH = re.compile(r"^[0-4](?:-[0-4]){2,3}$")

_DOSE_UNIT_WORDS = frozenset(
    {
        "tab",
        "tabs",
        "tablet",
        "tablets",
        "cap",
        "caps",
        "capsule",
        "capsules",
        "tsp",
        "ml",
        "drop",
        "drops",
        "puff",
        "puffs",
        "unit",
        "units",
        "x",
        "pc",
        "পিস",
        "টা",
        "টি",
        "বার",
        "দিন",
        "সপ্তাহ",
        "মাস",
        "day",
        "days",
        "d",
        "week",
        "weeks",
        "wk",
        "month",
        "months",
        "mon",
        "spoon",
        "spoons",
        "chamoch",
        "চামচ",
        "sachet",
        "sachets",
        "amp",
        "vial",
        "vials",
    }
)
# A number before one of these is an amount to take, which is evidence of a medicine.
_COUNT_UNITS = _DOSE_UNIT_WORDS - {
    "x",
    "বার",
    "দিন",
    "সপ্তাহ",
    "মাস",
    "day",
    "days",
    "d",
    "week",
    "weeks",
    "wk",
    "month",
    "months",
    "mon",
    "ml",
    "pc",
    "পিস",
    "টা",
    "টি",
}
_SITE_WORDS = frozenset({"eye", "ear", "nasal", "oral"})
_FREQUENCY_WORDS = frozenset(
    {
        "daily",
        "times",
        "time",
        "once",
        "twice",
        "thrice",
        "weekly",
        "monthly",
        "sos",
        "stat",
        "prn",
        "bid",
        "tid",
        "tds",
        "qid",
        "od",
        "bd",
        "hs",
        "দিনে",
        "বার",
        "সপ্তাহে",
        "মাসে",
        "প্রতিদিন",
        "দৈনিক",
        "half",
        "আধা",
        "অর্ধেক",
        "alternate",
        "alt",
    }
)
_AMBIGUOUS_TIMING = re.compile(
    r"\b(?:weekly|monthly|alternate|alt|sos|stat|prn|every|needed|required)\b|সপ্তাহে|মাসে|একদিন\s*পর|প্রয়োজন|দরকার|যখন",
    re.IGNORECASE,
)
_CONTINUE_WORDS = frozenset({"continue", "continued", "চলবে"})
_MEAL_WORDS = frozenset(
    {"খাবার", "খাবারের", "খালি", "ভরা", "পেটে", "food", "meal", "empty", "after", "before", "with"}
)
_INSTRUCTION_WORDS = (
    _DOSE_UNIT_WORDS
    | _FREQUENCY_WORDS
    | _CONTINUE_WORDS
    | _MEAL_WORDS
    | frozenset(
        {
            "half",
            "আধা",
            "অর্ধেক",
            "সপ্তাহে",
            "মাসে",
            "প্রতি",
            "প্রতিদিন",
            "দৈনিক",
            "for",
            "at",
            "and",
            "take",
            "night",
            "morning",
            "noon",
            "evening",
            "meals",
            "bedtime",
            "as",
            "needed",
            "when",
            "if",
            "every",
            "other",
            "to",
            "in",
            "apply",
            "use",
            "খাবারে",
            "সাথে",
            "সঙ্গে",
            "আগে",
            "পরে",
            "পর",
            "খাওয়ার",
            "রাত",
            "সকাল",
            "দুপুর",
            "বিকাল",
            "রাতে",
            "সকালে",
            "দুপুরে",
            "বিকেলে",
        }
    )
)
_SEPARATORS = frozenset({"|", "||", "-", "–", "—", ":", "=", "/"})

# Label lines: the first word names a non-medicine field (patient, vitals, tests, ...).
_LABEL_RE = re.compile(
    r"^\W*(?:name|patient|pt|age|sex|gender|address|addr|phone|mobile|mob|cell|contact|"
    r"date|dob|bp|b\.p|pulse|temp|temperature|wt|weight|ht|height|bmi|spo2|o2|rbs|fbs|"
    r"sugar|hb|cbc|test|tests|investigation|investigations|diagnosis|dx|complaint|c/o|"
    r"chief|advice|follow|next|visit|reg|mr|mrs|id|doctor|dr|chamber|hospital|clinic|"
    r"ix|o/e|allergy|allergies|bmdc|prescription|medicine|medicines|note|notes|signature|total|fee|fees|bill|amount|"
    r"ref|referred|pharmacy|received|serial|sl|ward|bed|result|"
    r"নাম|রোগী|বয়স|ঠিকানা|মোবাইল|ফোন|তারিখ|রোগ|পরীক্ষা|রক্ত|ওজন|প্রেশার|বিপি|"
    r"জ্বর|নিদান|পরামর্শ|ডাক্তার|চেম্বার|ফি|মোট)\b",
    re.IGNORECASE,
)
_NON_MEDICINE_WORDS = re.compile(
    r"\b(?:test|tests|investigation|cbc|hemoglobin|haemoglobin|creatinine|hba1c|ecg|lipid|urine|blood|"
    r"sugar|glucose|cholesterol|report|advice|diet|exercise|follow)\b",
    re.IGNORECASE,
)
_NON_MEDICINE_UNITS = re.compile(
    r"\b(?:mmhg|mmol|bpm|kg|cm|celsius|fahrenheit)\b|g/dl|mg/dl|/cumm|/ul|/mm|/min|°|℃",
    re.IGNORECASE,
)

# Derived timing (matched on the verbatim instruction after digit normalisation).
_MEAL_AFTER = re.compile(r"after\s+(?:the\s+)?(?:food|meals?)|ভরা\s*পেটে|খাবার(?:ের)?\s*পর|খাওয়ার\s*পর")
_MEAL_BEFORE = re.compile(
    r"before\s+(?:the\s+)?(?:food|meals?)|empty\s+stomach|খালি\s*পেটে|খাবার(?:ের)?\s*আগে|"
    r"খাওয়ার\s*আগে"
)
_MEAL_WITH = re.compile(r"with\s+(?:the\s+)?(?:food|meals?)|খাবারের\s*(?:সাথে|সঙ্গে)")
_DURATION = re.compile(
    r"(?<![\d+/\-–.])(?P<n>\d{1,4})\s*(?P<unit>days?|d|weeks?|wks?|months?|দিন|সপ্তাহ|মাস)"
    r"(?![A-Za-z])",
    re.IGNORECASE,
)
_DAYS_PER_UNIT = {
    "day": 1,
    "days": 1,
    "d": 1,
    "দিন": 1,
    "week": 7,
    "weeks": 7,
    "wk": 7,
    "wks": 7,
    "সপ্তাহ": 7,
    "month": 30,
    "months": 30,
    "মাস": 30,
}
_MAX_DURATION_DAYS = 3650


@dataclass
class ParsedMedicine:
    raw_text: str
    read_name: str | None = None
    read_strength: str | None = None
    read_form: str | None = None
    raw_instruction: str | None = None
    meal_relation: str = "unspecified"
    duration_days: int | None = None
    name_is_clear: bool = True
    _instruction_tokens: list[str] = field(default_factory=list, repr=False)


# ------------------------------------------------------------------- helpers


def normalize_text(text: str) -> str:
    """NFC, Bangla numerals as ASCII, half sign as 1/2, single spaces (for reading only)."""
    text = unicodedata.normalize("NFC", text).replace("\u00a0", " ").replace("\u200b", "")
    text = text.translate(_BANGLA_DIGITS).replace("½", "1/2")
    return re.sub(r"[ \t]+", " ", text).strip()


def _clean_verbatim(text: str) -> str:
    """Only what the spec allows: Unicode NFC and whitespace collapsing. No digit changes."""
    text = unicodedata.normalize("NFC", text).replace("\u00a0", " ").replace("\u200b", "")
    return re.sub(r"\s+", " ", text).strip()


def _letter_count(value: str) -> int:
    return len(re.findall(r"[^\W\d_]|[\u0980-\u09FF]", value))


def _comparable(token: str) -> str:
    return token.translate(_BANGLA_DIGITS).strip(",;:|()[]").lower()


def _canonical_form(printed: str) -> str:
    form = printed.lower()
    if form.startswith(("tab", "tb", "ট্যাব")) or form == "t":
        return "Tablet"
    if form.startswith(("cap", "ক্যাপ")):
        return "Capsule"
    if form.startswith(("syr", "syp", "সিরাপ")):
        return "Syrup"
    if form.startswith(("inj", "ইনজেকশন")):
        return "Injection"
    if form.startswith(("drop", "drp", "ড্রপ")):
        return "Drops"
    if form.startswith("susp"):
        return "Suspension"
    if form.startswith(("oint", "মলম")):
        return "Ointment"
    if form.startswith("cream"):
        return "Cream"
    if form.startswith(("gel", "জেল")):
        return "Gel"
    if form.startswith("sach"):
        return "Sachet"
    if form.startswith("neb"):
        return "Nebule"
    if form.startswith("supp"):
        return "Suppository"
    if form.startswith(("powder", "pwd")):
        return "Powder"
    if form.startswith("lotion"):
        return "Lotion"
    return printed


def _split_form(token: str) -> tuple[str | None, str | None]:
    """(canonical form, rest-of-token) when the token starts with a dosage-form prefix."""
    match = _FORM_TOKEN.match(token)
    if match is None:
        return None, None
    return _canonical_form(match.group("form")), (match.group("rest") or None)


def _dose_end(tokens: list[str], index: int) -> int | None:
    """Exclusive end of a complete dose pattern starting at ``index``, else None.

    OCR may split a dose over tokens (``1 + 0 + 1``); the joined text must match exactly.
    """
    for end in range(index + 1, min(len(tokens), index + 9) + 1):
        joined = "".join(tokens[index:end]).rstrip(",;:").translate(_BANGLA_DIGITS)
        joined = joined.replace("½", "1/2")
        if "+" not in joined and "-" not in joined and "–" not in joined:
            continue
        reading = joined.translate(_CONFUSABLE).replace("–", "-")
        if _DOSE_PLUS.fullmatch(reading):
            return end
        if _DOSE_DASH.fullmatch(reading):
            return end
    return None


def _fix_numeric_run(token: str) -> str:
    """Map OCR letter confusions inside the leading number of a strength (5OOmg -> 500mg)."""
    match = re.match(r"^([0-9OolIS.]+)(.*)$", token)
    if match and re.search(r"\d", match.group(1)):
        return match.group(1).translate(_CONFUSABLE) + match.group(2)
    return token


def _strength_at(tokens: list[str], index: int) -> tuple[int, str] | None:
    """(exclusive end, verbatim-normalised strength text) for a unit strength at ``index``."""
    token = _fix_numeric_run(tokens[index].translate(_BANGLA_DIGITS).strip(",;"))
    single = _UNIT_TOKEN.fullmatch(token)
    if single is not None:
        return index + 1, _format_strength(
            single.group("num"),
            single.group("unit"),
            single.group("vol"),
            single.group("vunit"),
        )
    head = _UNIT_RATIO_HEAD.fullmatch(token)
    if head is not None and index + 1 < len(tokens):
        vunit = tokens[index + 1].translate(_BANGLA_DIGITS).strip(",;")
        if _VOLUME_UNIT.fullmatch(vunit):
            return index + 2, _format_strength(
                head.group("num"), head.group("unit"), head.group("vol"), vunit
            )
    if _NUM.fullmatch(token) and index + 1 < len(tokens):
        unit = tokens[index + 1].translate(_BANGLA_DIGITS).strip(",;")
        if _UNIT_WORD.fullmatch(unit):
            return index + 2, _format_strength(token, unit, None, None)
    return None


def _format_strength(num: str, unit: str, vol: str | None, vunit: str | None) -> str:
    if unit == "%":
        text = f"{num}%"
    elif unit.lower() == "iu":
        text = f"{num} IU"
    else:
        text = f"{num} {unit.lower()}"
    if vunit:
        text += f"/{vol} {vunit.lower()}" if vol else f"/{vunit.lower()}"
    return text


def _evidence_at(tokens: list[str], index: int) -> bool:
    if index >= len(tokens):
        return False
    if _dose_end(tokens, index) is not None or _strength_at(tokens, index) is not None:
        return True
    if _is_count(tokens, index):
        return True
    return _comparable(tokens[index]) in _FREQUENCY_WORDS


def _is_count(tokens: list[str], index: int) -> bool:
    """An amount such as "1 sachet" or "2 puff"."""
    return (
        index + 1 < len(tokens)
        and _NUM.fullmatch(_comparable(tokens[index])) is not None
        and _comparable(tokens[index + 1]).rstrip(".") in _COUNT_UNITS
    )


def _has_evidence_from(tokens: list[str], index: int) -> bool:
    return any(_evidence_at(tokens, position) for position in range(index, len(tokens)))


def _is_label_line(text: str) -> bool:
    return bool(
        _LABEL_RE.match(text)
        or _NON_MEDICINE_WORDS.search(text)
        or _NON_MEDICINE_UNITS.search(text)
    )


def _has_list_mark(tokens: list[str]) -> bool:
    """A leading list number. "1 + 0 + 1" and "2 tsp" open with a dose, not a list number."""
    if len(tokens) < 2:
        return False
    first = tokens[0].translate(_BANGLA_DIGITS)
    if not _LIST_MARK.match(first):
        return False
    if not _NUM.fullmatch(first):
        return True
    following = _comparable(tokens[1])
    if following[:1] in {"+", "-", "–", "/", "½"}:
        return False
    # "2 tab daily" is an amount; "2 Tab. Napa 500mg" and "2 Tab Napa" are list entries.
    if following.rstrip(".") in _DOSE_UNIT_WORDS and _split_form(tokens[1])[0] is not None:
        after = _comparable(tokens[2]) if len(tokens) > 2 else ""
        return bool(_LETTER.search(after)) and after not in _INSTRUCTION_WORDS
    return following not in _INSTRUCTION_WORDS


def _without_list_mark(tokens: list[str]) -> list[str]:
    if _has_list_mark(tokens):
        return tokens[1:]
    return tokens


# ----------------------------------------------------------------- start parsing


def _trailing_form_start(tokens: list[str]) -> _Start | None:
    """A name followed by its form. A choice like "(125/250)" stays an instruction, because
    which one the doctor ticked cannot be read."""
    for index, token in enumerate(tokens[:6]):
        match = _TRAILING_FORM.match(token)
        if match is None:
            continue
        head = tokens[:index]
        qualifiers: set[str] = set()
        while head and _comparable(head[-1]).strip(".") in _FORM_QUALIFIERS:
            qualifiers.add(_comparable(head.pop()).strip("."))
        strength = _strength_at(tokens, index + 1) if index + 1 < len(tokens) else None
        after = strength[0] if strength else index + 1
        words = [_comparable(word).strip(".") for word in head]
        if (
            not 1 <= len(words) <= 3
            or _letter_count(words[0]) < 4
            or not all(_LETTER.search(word) for word in words)
            or any(word in _INSTRUCTION_WORDS | _NOT_A_BRAND for word in words)
        ):
            return None
        form = "Inhaler" if match.group("inhaler") else "Spray"
        if form == "Spray" and "nasal" in qualifiers:
            form = "Nasal Spray"
        return _Start(
            form=form,
            name=" ".join(word.strip(",;:|") for word in head),
            strength=strength[1] if strength else None,
            instruction=tokens[after:],
        )
    return None


_NOT_A_BRAND = frozenset(
    {
        "your",
        "this",
        "same",
        "steam",
        "using",
        "inhale",
        "through",
        "spacer",
        "continue",
        "stop",
        "shake",
        "demonstrate",
        "technique",
        "avoid",
        "check",
        "salt",
        "water",
        "saline",
    }
)


@dataclass
class _Start:
    form: str | None
    name: str | None
    strength: str | None
    instruction: list[str]


def _read_name(tokens: list[str], has_form: bool) -> tuple[list[str], int]:
    collected: list[str] = []
    index = 0
    while index < len(tokens) and len(collected) < 6:
        token = tokens[index]
        comparable = _comparable(token)
        if not comparable or comparable in _SEPARATORS:
            break
        if _dose_end(tokens, index) is not None or _strength_at(tokens, index) is not None:
            break
        if _NUM.fullmatch(comparable):
            following = _comparable(tokens[index + 1]) if index + 1 < len(tokens) else ""
            if following in _DOSE_UNIT_WORDS or _evidence_at(tokens, index + 1):
                break
            # "Seclo 20 <dose later>": the number is the strength, not part of the brand.
            if collected and _has_evidence_from(tokens, index + 1):
                break
            # "3 Bion" keeps its leading number; a bare number before a dose is the strength.
            if not collected and not _LETTER.search(following):
                break
            # A number with nothing instruction-like after it belongs to the brand (Losectil 20).
            collected.append(token)
            index += 1
            continue
        if collected and token == "D":  # "Osteocal D", "Vit D"; a lone d elsewhere means days
            collected.append(token)
            index += 1
            continue
        if _comparable(token) in _INSTRUCTION_WORDS or not _LETTER.search(comparable):
            break
        collected.append(token)
        index += 1
    if not has_form and _letter_count(" ".join(collected)) < 3:
        return [], 0
    return collected, index


def _read_strength(tokens: list[str], index: int, has_name: bool) -> tuple[str | None, int]:
    position = index
    if has_name:
        while position < len(tokens) and tokens[position] in _SEPARATORS:
            position += 1
    if position >= len(tokens):
        return None, index
    unit = _strength_at(tokens, position)
    if unit is not None:
        return unit[1], unit[0]
    if _dose_end(tokens, position) is not None:
        return None, index
    token = tokens[position].translate(_BANGLA_DIGITS).strip(",;")
    if has_name and _COMBO.fullmatch(token) and token not in {"1/2"}:
        return token, position + 1
    if has_name and _NUM.fullmatch(token) and position + 1 < len(tokens):
        # Only directly before a dose or frequency; "2 chamoch" is an amount, not a strength.
        if (
            _dose_end(tokens, position + 1) is not None
            or _comparable(tokens[position + 1]) in _FREQUENCY_WORDS | _MEAL_WORDS
        ):
            return token, position + 1
    return None, index


def _try_start(tokens: list[str], numbered: bool) -> _Start | None:
    if tokens and _RX.match(tokens[0]):
        tokens = tokens[1:]
    if not tokens:
        return None
    if _has_site_form(tokens):
        tokens = tokens[1:]
    form, rest = _split_form(tokens[0])
    if form is not None:
        tokens = ([rest] if rest else []) + tokens[1:]
    has_form = form is not None
    name_tokens, after_name = _read_name(tokens, has_form)
    name = " ".join(token.strip(",;:|") for token in name_tokens).strip(" -") or None
    if name is not None and _letter_count(name) < 3:
        name = None
    strength, after_strength = _read_strength(tokens, after_name, has_name=name is not None)
    if strength is None:
        after_strength = after_name
    if not has_form:
        # Without a dosage-form prefix, a medicine needs a strength or dose, and either
        # a name or a list number.
        signal = strength is not None or _has_evidence_from(tokens, 0)
        if not signal or (name is None and not numbered):
            return None
    return _Start(form=form, name=name, strength=strength, instruction=tokens[after_strength:])


def _has_site_form(tokens: list[str]) -> bool:
    """ "Eye drop X" and "Nasal drops X": the site word belongs to the form, not the name."""
    return (
        len(tokens) > 2
        and _comparable(tokens[0]) in _SITE_WORDS
        and _split_form(tokens[1])[0] is not None
    )


def _build(tokens: list[str], raw: str) -> ParsedMedicine | None:
    has_form = _split_form(tokens[0])[0] is not None or (
        len(tokens) > 1 and bool(_RX.match(tokens[0])) and _split_form(tokens[1])[0] is not None
    )
    attempts: list[tuple[list[str], bool]] = []
    if _has_list_mark(tokens):
        attempts.append((tokens[1:], True))
    attempts.append((tokens, False))
    for candidate, numbered in attempts:
        if not has_form and _is_label_line(" ".join(candidate)):
            return None
        start = _trailing_form_start(candidate) or _try_start(candidate, numbered)
        if start is not None:
            medicine = ParsedMedicine(raw_text=raw)
            medicine.read_name = start.name
            medicine.read_strength = start.strength
            medicine.read_form = start.form
            medicine._instruction_tokens = list(start.instruction)
            return medicine
    return None


def written_meal_relation(text: str | None) -> str:
    """The meal timing that is written, or "unspecified" when none or several are."""
    reading = unicodedata.normalize("NFC", text or "").lower()
    meals = [
        key
        for key, pattern in (
            ("after_food", _MEAL_AFTER),
            ("before_food", _MEAL_BEFORE),
            ("with_food", _MEAL_WITH),
        )
        if pattern.search(reading)
    ]
    return meals[0] if len(meals) == 1 else "unspecified"


def split_name(text: str | None) -> tuple[str | None, str | None, str | None]:
    """(name, strength, form) from a name that may still hold all three: "Tab. Napa 500 mg".

    A bare number stays in the name when it cannot be told from one ("Cef-3", "Vitamin B 1").
    """
    items = parse_prescription_text(normalize_text(text or ""))
    if len(items) != 1 or not items[0].read_name or items[0].raw_instruction:
        return None, None, None
    return items[0].read_name, items[0].read_strength, items[0].read_form


def is_label_line(text: str | None) -> bool:
    """True for a line about the patient, a test, a diagnosis or a visit."""
    return _is_label_line(normalize_text(text or ""))


def has_medicine_evidence(text: str | None) -> bool:
    """True when a line holds a form, a strength, a dose or a frequency."""
    tokens = normalize_text(text or "").split()
    return any(
        _split_form(token)[0] is not None or _evidence_at(tokens, position)
        for position, token in enumerate(tokens)
    )


def _derive(medicine: ParsedMedicine) -> None:
    """Derived fields come from the verbatim instruction; the verbatim text is never changed."""
    text = " ".join(medicine._instruction_tokens)
    medicine.raw_instruction = text or None
    reading = text.translate(_BANGLA_DIGITS).lower()
    medicine.meal_relation = written_meal_relation(text)

    medicine.duration_days = None
    durations = [
        int(match.group("n")) * _DAYS_PER_UNIT[match.group("unit").lower()]
        for match in _DURATION.finditer(reading)
    ]
    # Two durations mean a changing dose (a taper), so no single length is claimed.
    if len(durations) == 1 and not _AMBIGUOUS_TIMING.search(reading):
        days = durations.pop()
        if 1 <= days <= _MAX_DURATION_DAYS:
            medicine.duration_days = days


def _is_instruction_only(tokens: list[str]) -> bool:
    """Continuation text: timing, dose, duration or 'continue' only; no strength or form."""
    if _split_form(tokens[0])[0] is not None:
        return False
    if any(_strength_at(tokens, position) is not None for position in range(len(tokens))):
        return False
    # A line opening with an unknown word ("ORS 1 sachet after ...") may be another medicine.
    opening = _comparable(tokens[0])
    if (
        _LETTER.search(opening)
        and opening not in _INSTRUCTION_WORDS
        and _dose_end(tokens, 0) is None
        and any(_evidence_at(tokens, position) for position in range(1, len(tokens)))
    ):
        return False
    if any(_comparable(token) in _CONTINUE_WORDS | _MEAL_WORDS for token in tokens):
        return True
    if any(_dose_end(tokens, position) is not None for position in range(len(tokens))):
        return True
    joined = " ".join(tokens).translate(_BANGLA_DIGITS)
    return bool(_DURATION.search(joined)) or any(
        _comparable(token) in _FREQUENCY_WORDS for token in tokens
    )


def _split_segments(raw: str) -> list[str]:
    cleaned = _clean_verbatim(raw)
    if not cleaned:
        return []
    cleaned = _GLUED_STRENGTH.sub(" ", cleaned)
    cleaned = _GLUED_DOSE.sub(r"\1 ", cleaned)
    return [part.strip() for part in _MERGED_NUMBER.split(cleaned) if part.strip()]


def _has_dose_or_strength(tokens: list[str]) -> bool:
    return any(
        _dose_end(tokens, position) is not None or _strength_at(tokens, position) is not None
        for position in range(len(tokens))
    )


def _split_merged(tokens: list[str]) -> list[list[str]]:
    """Split a line that holds two medicines: a bare form prefix after a dose or strength.

    "1 cap" and "1 tab" are counts inside one medicine, so a number before the prefix blocks
    the split.
    """
    parts: list[list[str]] = []
    current: list[str] = []
    for index, token in enumerate(tokens):
        form, rest = _split_form(token)
        previous = _comparable(tokens[index - 1]) if index else ""
        if (
            current
            and index < len(tokens) - 1
            and form is not None
            and rest is None
            and not _NUM.fullmatch(previous)
            and _has_dose_or_strength(current)
        ):
            parts.append(current)
            current = []
        current.append(token)
    parts.append(current)
    return parts


def parse_prescription_text(text: str) -> list[ParsedMedicine]:
    """Parse OCR text into medicine items (at most ``MAX_MEDICINES``)."""
    items: list[ParsedMedicine] = []
    current: ParsedMedicine | None = None
    for raw_line in (text or "").splitlines():
        for segment in (
            " ".join(part)
            for piece in _split_segments(raw_line)
            for part in _split_merged(piece.split(" "))
        ):
            tokens = _MISREAD_TAB.sub("Tab. ", segment).split(" ")
            started = _build(tokens, segment)
            if started is not None:
                if len(items) >= MAX_MEDICINES:
                    break
                items.append(started)
                current = started
                continue
            body = _without_list_mark(tokens)
            if _is_label_line(" ".join(body)):
                # Exclusions win over evidence: a label line never becomes a medicine
                # and never receives continuation text.
                current = None
                continue
            if current is not None and _is_instruction_only(tokens):
                current.raw_text = f"{current.raw_text}\n{segment}"
                current._instruction_tokens.extend(tokens)
                continue
            if _has_evidence_from(tokens, 0):
                if len(items) >= MAX_MEDICINES:
                    break
                orphan = ParsedMedicine(raw_text=segment)
                orphan._instruction_tokens = list(tokens)
                items.append(orphan)
                current = orphan
                continue
            current = None
    for item in items:
        _derive(item)
    return items
