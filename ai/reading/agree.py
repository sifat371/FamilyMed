"""Is a dose that two readers agree on safe to show without a question?

    uv run --project backend python ai/reading/agree.py SET_DIR RUN_A RUN_B

Uses answers saved by measure.py. Lines are paired by the medicine name.
"""

import json
import sys
from collections import Counter, defaultdict
from math import comb
from pathlib import Path

from measure import _cloud_results_as_parsed, days_of, dose_of, normalize_for_match, tidy
from rapidfuzz import fuzz

from app.prescriptions.cloud import ExtractedPrescription


def lines(run: Path, image: str) -> list | None:
    answer = json.loads((run / f"{image}.json").read_text())
    answer.pop("seconds")
    if "error" in answer:
        return None
    reading = ExtractedPrescription.model_validate(answer)
    for medicine in reading.medicines:
        tidy(medicine)
    return _cloud_results_as_parsed(reading)


def take(name: str, free: list, at_least: int):
    def close(item):
        return fuzz.ratio(normalize_for_match(name), normalize_for_match(item.read_name or ""))

    best = max(free, key=close, default=None)
    if best is None or close(best) < at_least:
        return None
    free.remove(best)
    return best


def upper_limit(wrong: int, total: int) -> float:
    """Clopper-Pearson, the upper end of the two-sided 95% interval."""
    if total == 0 or wrong == total:
        return 1.0
    low, high = wrong / total, 1.0
    for _ in range(60):
        p = (low + high) / 2
        below = sum(comb(total, k) * p**k * (1 - p) ** (total - k) for k in range(wrong + 1))
        low, high = (p, high) if below > 0.025 else (low, p)
    return high


def main() -> None:
    folder, first, second = map(Path, sys.argv[1:4])
    tally: dict[str, Counter] = defaultdict(Counter)
    for page in json.loads((folder / "truth.json").read_text()):
        a, b = lines(first, page["image"]), lines(second, page["image"])
        for group in (page["style"], "ALL"):
            tally[group]["pages A could not read"] += a is None
            tally[group]["pages B could not read"] += b is None
        if a is None:
            continue
        pairs = {id(item): None for item in a}
        free = list(b or [])
        for item in a:
            pairs[id(item)] = take(item.read_name or "", free, 60)
        left = list(a)
        for medicine in page["medicines"]:
            item = take(medicine["brand"], left, 45)
            if item is None:
                continue
            other = pairs[id(item)]
            for what, read in (("dose", lambda i: dose_of(i.raw_instruction)), ("days", days_of)):
                value = read(item)
                right = value == medicine[what]
                same = other is not None and value is not None and value == read(other)
                for group in (page["style"], "ALL"):
                    tally[group][f"{what} lines"] += 1
                    tally[group][f"{what} wrong"] += not right
                    tally[group][f"{what} agreed"] += same
                    tally[group][f"{what} agreed but wrong"] += same and not right
    for group, t in tally.items():
        print(f"\n{group}: A failed {t['pages A could not read']}, "
              f"B failed {t['pages B could not read']} pages")
        for what in ("dose", "days"):
            n, wrong = t[f"{what} lines"], t[f"{what} wrong"]
            agreed, missed = t[f"{what} agreed"], t[f"{what} agreed but wrong"]
            print(f"  {what}: {n} lines, A wrong {wrong}; agreed {agreed} ({agreed / n:.0%}), "
                  f"of these wrong {missed} (95% limit {upper_limit(missed, agreed):.1%}); "
                  f"disagreement caught {wrong - missed}/{wrong}")


if __name__ == "__main__":
    main()
