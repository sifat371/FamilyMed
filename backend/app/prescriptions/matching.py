"""Suggest medicine_master entries for a read name. Suggestions never replace what was read.

Two stages: a pg_trgm prefilter in SQL (uses the GIN trigram index), then a
rapidfuzz rerank in Python where strength agreement matters.
"""

from __future__ import annotations

import re
import unicodedata
from dataclasses import dataclass
from uuid import UUID

from rapidfuzz import fuzz
from sqlalchemy import func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.medications.models import MedicineMaster

MAX_CANDIDATES = 4
PREFILTER_LIMIT = 80
MIN_SCORE = 55.0
WIDE_SIMILARITY = 0.4
MIN_WIDE_LETTERS = 5
LIKELY_NAME_SCORE = 90.0
_NUMBER = re.compile(r"\d+(?:\.\d+)?")


@dataclass(frozen=True)
class MedicineRow:
    id: UUID
    brand_name: str | None
    generic_name: str
    strength: str | None
    dosage_form: str | None


@dataclass(frozen=True)
class CandidateMatch:
    medicine_master_id: UUID
    name: str
    strength: str | None
    dosage_form: str | None
    generic_name: str | None
    score: float


@dataclass(frozen=True)
class MatchResult:
    candidates: list[CandidateMatch]
    # "likely" | "unsure" | "unreadable"
    confidence: str


def normalize_for_match(value: str | None) -> str:
    """Lowercase letters and digits only; Bangla letters are kept."""
    if not value:
        return ""
    text = unicodedata.normalize("NFC", value).lower()
    text = re.sub(r"[^a-z0-9\u0980-\u09FF\u00C0-\u024F]+", " ", text)
    return re.sub(r"\s+", " ", text).strip()


def strength_numbers(value: str | None) -> list[float]:
    if not value:
        return []
    return [float(number) for number in _NUMBER.findall(value.replace(",", "."))]


def _strength_relation(read: str | None, master: str | None) -> str:
    """ "agree", "conflict" or "unknown" for two strength strings."""
    read_numbers = strength_numbers(read)
    master_numbers = strength_numbers(master)
    if not read_numbers or not master_numbers:
        return "unknown"
    return "agree" if read_numbers == master_numbers else "conflict"


def misread_variants(read_name: str | None) -> list[str]:
    """Other ways to look a name up when the photo was read badly: "lose clil 20" as
    "loseclil", "filmet ro" as "filmet". Used for suggestions only, never as the name."""
    query = normalize_for_match(read_name)
    words = [word for word in query.split() if not word.isdigit()]
    variants = ["".join(words)] + [word for word in words[:1] if len(word) >= 5]
    return [v for v in dict.fromkeys(variants) if len(v) >= 5 and v != query]


def _name_score(query: str, name: str) -> float:
    """Similarity, except for a name cut out of a longer word: "azmosol" is not Azmo."""
    if not name or re.search(rf"[^\W\d_]{re.escape(name)}|{re.escape(name)}[^\W\d_]", query):
        return 0.0
    return fuzz.WRatio(query, name)


def rank_candidates(
    read_name: str | None,
    read_strength: str | None,
    rows: list[MedicineRow],
    read_form: str | None = None,
) -> MatchResult:
    """Pure ranking. Returns up to ``MAX_CANDIDATES`` candidates and a confidence."""
    query = normalize_for_match(read_name)
    if len(query.replace(" ", "")) < 3:
        return MatchResult(candidates=[], confidence="unreadable")

    variants = misread_variants(read_name)
    # A number left in the name can only help to order suggestions.
    strength_hint = read_strength or " ".join(_NUMBER.findall(query)) or None
    form = (read_form or "").lower()
    scored: list[tuple[float, bool, float, CandidateMatch]] = []
    for row in rows:
        brand = normalize_for_match(row.brand_name)
        generic = normalize_for_match(row.generic_name)
        name_score = max(_name_score(query, brand), _name_score(query, generic))
        relation = _strength_relation(strength_hint, row.strength)
        # A plain ratio: a short brand inside a longer misread word is not a match.
        close = max((fuzz.ratio(variant, brand) for variant in variants if brand), default=0.0)
        score = max(name_score, close - 5.0)
        if relation == "agree":
            score = min(100.0, score + 8.0)
        elif relation == "conflict":
            score = max(0.0, score - 20.0)
        if score < MIN_SCORE:
            continue
        candidate = CandidateMatch(
            medicine_master_id=row.id,
            name=row.brand_name or row.generic_name,
            strength=row.strength,
            dosage_form=row.dosage_form,
            generic_name=row.generic_name,
            score=round(score, 1),
        )
        same_form = bool(form) and (row.dosage_form or "").lower().startswith(form)
        scored.append((score, same_form, name_score, candidate))

    scored.sort(key=lambda item: (-item[0], not item[1], -item[2], item[3].name.lower()))
    top = scored[:MAX_CANDIDATES]
    candidates = [item[3] for item in top]

    confidence = "unsure"
    if top:
        _, _, best_name_score, best = top[0]
        read_numbers = strength_numbers(read_strength)
        strength_consistent = bool(read_numbers) and (
            _strength_relation(read_strength, best.strength) == "agree"
        )
        if best_name_score >= LIKELY_NAME_SCORE and strength_consistent:
            confidence = "likely"
    return MatchResult(candidates=candidates, confidence=confidence)


async def fetch_prefilter_rows(
    session: AsyncSession, read_name: str | None, *, wide: bool = False
) -> list[MedicineRow]:
    """pg_trgm prefilter over active medicines. Returns a bounded number of rows."""
    query = normalize_for_match(read_name)
    if len(query.replace(" ", "")) < 3:
        return []
    text = MedicineMaster.normalized_search_text
    variants = misread_variants(read_name)
    if wide and len(query) >= MIN_WIDE_LETTERS:
        variants.append(query)
    result = await session.execute(
        select(
            MedicineMaster.id,
            MedicineMaster.brand_name,
            MedicineMaster.generic_name,
            MedicineMaster.strength,
            MedicineMaster.dosage_form,
        )
        .where(
            MedicineMaster.active.is_(True),
            or_(
                text.op("%")(query),
                text.like(f"{query}%"),
                *(
                    # The wide look reads the whole list, so it is kept for when nothing fits.
                    func.word_similarity(variant, text) > WIDE_SIMILARITY
                    if wide
                    else text.op("%>")(variant)
                    for variant in variants
                ),
            ),
        )
        .order_by(
            func.greatest(*(func.word_similarity(q, text) for q in {query, *variants})).desc(),
            MedicineMaster.id,
        )
        .limit(PREFILTER_LIMIT)
    )
    return [
        MedicineRow(
            id=row.id,
            brand_name=row.brand_name,
            generic_name=row.generic_name,
            strength=row.strength,
            dosage_form=row.dosage_form,
        )
        for row in result.all()
    ]


async def match_medicine(
    session: AsyncSession,
    read_name: str | None,
    read_strength: str | None,
    read_form: str | None = None,
) -> MatchResult:
    if normalize_for_match(read_name) == "":
        return MatchResult(candidates=[], confidence="unreadable")
    rows = await fetch_prefilter_rows(session, read_name)
    result = rank_candidates(read_name, read_strength, rows, read_form)
    if result.candidates:
        return result
    rows = await fetch_prefilter_rows(session, read_name, wide=True)
    return rank_candidates(read_name, read_strength, rows, read_form)
