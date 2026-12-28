"""Measure prescription reading against known answers, through the server's own code.

    python ai/reading/measure.py read  SET_DIR RUN_DIR --url http://127.0.0.1:18090
    python ai/reading/measure.py score SET_DIR RUN_DIR   (needs the medicine list in a database)

`read` saves each answer, so matching can be improved without asking the model again. A value counts
as "shown as certain" when the app would show it without a question.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import re
import sys
import time
from collections import defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "backend"))

from app.prescriptions.cloud import CloudExtractionError, ExtractedPrescription  # noqa: E402
from app.prescriptions.images import _decode_and_reencode  # noqa: E402
from app.prescriptions.matching import match_medicine, normalize_for_match  # noqa: E402
from app.prescriptions.own_reader import OwnReader, tidy  # noqa: E402
from app.prescriptions.parser import written_meal_relation  # noqa: E402
from app.prescriptions.service import _cloud_results_as_parsed, is_medicine_line  # noqa: E402

DIGITS = str.maketrans("০১২৩৪৫৬৭৮৯", "0123456789")
PATTERN = re.compile(r"(?:1/2|½|\d)(?:\s*\+\s*(?:1/2|½|\d)){2,3}")


async def read(args) -> None:
    truth = json.loads((args.set / "truth.json").read_text())
    args.run.mkdir(parents=True, exist_ok=True)
    reader = OwnReader(args.url)
    for page in truth[: args.limit]:
        target = args.run / (page["image"] + ".json")
        if target.exists():
            continue
        jpeg = _decode_and_reencode((args.set / page["image"]).read_bytes())
        start = time.monotonic()
        try:
            answer = (await reader.read(jpeg)).model_dump(mode="json")
        except CloudExtractionError as error:
            answer = {"error": str(error)}
        answer["seconds"] = round(time.monotonic() - start, 1)
        target.write_text(json.dumps(answer, ensure_ascii=False, indent=1))


def dose_of(text: str | None) -> str | None:
    found = PATTERN.search((text or "").translate(DIGITS))
    return re.sub(r"\s", "", found.group()).replace("½", "1/2") if found else None


def days_of(item) -> int | None:
    text = (item.raw_instruction or "").translate(DIGITS)
    found = re.search(r"(\d+)\s*(?:days?|দিন)", text, re.I)
    return int(found.group(1)) if found else item.duration_days


async def score(args) -> None:
    from rapidfuzz import fuzz

    from app.db import async_session_factory, engine

    truth = json.loads((args.set / "truth.json").read_text())
    totals: dict[str, dict[str, float]] = defaultdict(lambda: defaultdict(float))
    async with async_session_factory() as session:
        for page in truth:
            path = args.run / (page["image"] + ".json")
            if not path.exists():
                continue
            answer = json.loads(path.read_text())
            tally = totals[page["style"]]
            tally["pages"] += 1
            tally["seconds"] += answer.pop("seconds")
            tally["medicines"] += len(page["medicines"])
            if "error" in answer:
                tally["failed pages"] += 1
                continue
            reading = ExtractedPrescription.model_validate(answer)
            if not args.untidied:
                for medicine in reading.medicines:
                    tidy(medicine)
            items = _cloud_results_as_parsed(reading)
            read_items = [
                (i, await match_medicine(session, i.read_name, i.read_strength, i.read_form))
                for i in items
            ]
            if not args.untidied:
                read_items = [pair for pair in read_items if is_medicine_line(*pair)]
            free = list(range(len(read_items)))
            for medicine in page["medicines"]:
                brand = normalize_for_match(medicine["brand"])

                def closeness(n, brand=brand, lines=read_items):
                    item, match = lines[n]
                    names = [c.name for c in match.candidates]
                    listed = brand in map(normalize_for_match, names)
                    return fuzz.ratio(brand, normalize_for_match(item.read_name)) + 100 * listed

                best = max(free, key=closeness, default=None)
                if best is None or closeness(best) < 45:
                    tally["missed"] += 1
                    if args.verbose:
                        print(page["image"], "MISSED", medicine["brand"])
                    continue
                free.remove(best)
                item, match = read_items[best]
                names = [normalize_for_match(c.name) for c in match.candidates]
                exact = [
                    (normalize_for_match(c.name), c.strength, c.dosage_form)
                    for c in match.candidates
                ]
                whole = (brand, medicine["strength"], medicine["form"])
                tally["name first"] += names[:1] == [brand]
                tally["name in 3"] += brand in names[:3]
                tally["product first"] += exact[:1] == [whole]
                tally["product in 4"] += whole in exact
                dose_ok = dose_of(item.raw_instruction) == medicine["dose"]
                days_ok = days_of(item) == medicine["days"]
                tally["dose right"] += dose_ok
                tally["days right"] += days_ok
                meal_ok = written_meal_relation(item.raw_instruction) == medicine["meal"]
                tally["meal right"] += meal_ok
                # Meal timing has no question mark of its own: the app shows it as read.
                tally["WRONG BUT CERTAIN"] += item.meal_relation not in (
                    "unspecified",
                    medicine["meal"],
                )
                sure_name = match.confidence == "likely" and item.name_is_clear
                asks = "(?)" in (item.raw_instruction or "")
                tally["shown certain"] += sure_name
                tally["WRONG BUT CERTAIN"] += sure_name and exact[:1] != [whole]
                tally["dose certain"] += bool(item.raw_instruction) and not asks
                tally["WRONG BUT CERTAIN"] += (
                    bool(item.raw_instruction) and not asks and not (dose_ok and days_ok)
                )
                if args.verbose and not (dose_ok and days_ok and whole in exact):
                    print(page["image"], medicine, "<-", item.read_name, item.read_strength,
                          item.raw_instruction, item.duration_days, exact[:2])
            for n in free:
                tally["extra lines"] += 1
                if args.verbose:
                    print(page["image"], "EXTRA", read_items[n][0].raw_text[:80])
    await engine.dispose()
    everything: dict[str, float] = defaultdict(float)
    for tally in totals.values():
        for key, value in tally.items():
            everything[key] += value
    totals["ALL"] = everything
    keys = ["pages", "failed pages", "medicines", "missed", "extra lines", "name first",
            "name in 3", "product first", "product in 4", "dose right", "days right", "meal right",
            "shown certain", "dose certain", "WRONG BUT CERTAIN"]
    print("| |" + "|".join(totals) + "|\n|---|" + "---|" * len(totals))
    for key in keys:
        cells = []
        for tally in totals.values():
            value = int(tally[key])
            share = key in keys[5:14] and tally["medicines"]
            percent = f" ({100 * value / tally['medicines']:.0f}%)" if share else ""
            cells.append(f"{value}{percent}")
        print(f"|{key}|" + "|".join(cells) + "|")
    times = [f"{tally['seconds'] / tally['pages']:.1f}" for tally in totals.values()]
    print("|seconds a page|" + "|".join(times) + "|")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("what", choices=["read", "score"])
    parser.add_argument("set", type=Path)
    parser.add_argument("run", type=Path)
    parser.add_argument("--url", default="http://127.0.0.1:18090")
    parser.add_argument("--limit", type=int)
    parser.add_argument("--verbose", action="store_true")
    parser.add_argument("--untidied", action="store_true", help="score the model's bare answer")
    args = parser.parse_args()
    asyncio.run(read(args) if args.what == "read" else score(args))


if __name__ == "__main__":
    main()
