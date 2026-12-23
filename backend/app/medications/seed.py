"""Idempotent loader for the bundled medicine list.

Run after migrations: ``python -m app.medications.seed``.

* Rows get deterministic UUIDv5 ids, so a rerun cannot duplicate medicines.
* One transaction loads everything. A partial load rolls back, so the presence of any row
  for a dataset version means that version is complete, and a rerun can skip it quickly.
* Batches keep memory small (the production host has 512 MB of RAM).
* Logs contain counts only, never medicine names.
"""

from __future__ import annotations

import asyncio
import csv
import gzip
import logging
import sys
import uuid
from collections.abc import Iterator
from pathlib import Path

from sqlalchemy import exists, select
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.medications.models import MedicineMaster
from app.prescriptions.matching import normalize_for_match

logger = logging.getLogger("familymed.seed")

DATASET_VERSION = "bd-allopathic-v1"
SOURCE_NAME = "ArnobBot/Medicine-Dataset-of-Bangladesh"
DATA_FILE = Path(__file__).parent / "data" / "bd_medicines_v1.csv.gz"
BATCH_SIZE = 1000
_NAMESPACE = uuid.uuid5(uuid.NAMESPACE_URL, "https://familymed.invalid/medicine-master")
_LIMITS = {
    "brand_name": 160,
    "generic_name": 160,
    "strength": 80,
    "dosage_form": 80,
    "manufacturer": 160,
}


def medicine_id(
    version: str, brand: str, generic: str, strength: str, form: str, maker: str
) -> uuid.UUID:
    key = "\x1f".join([version, brand, generic, strength, form, maker])
    return uuid.uuid5(_NAMESPACE, key)


def _clip(name: str, value: str) -> str:
    return value[: _LIMITS[name]]


def iter_medicine_rows(path: Path, version: str) -> Iterator[dict]:
    with gzip.open(path, mode="rt", encoding="utf-8", newline="") as handle:
        for raw in csv.DictReader(handle):
            brand = (raw.get("brand_name") or "").strip()
            generic = (raw.get("generic_name") or "").strip()
            if not brand or not generic:
                continue
            strength = (raw.get("strength") or "").strip()
            form = (raw.get("dosage_form") or "").strip()
            maker = (raw.get("manufacturer") or "").strip()
            brand_c = _clip("brand_name", brand)
            generic_c = _clip("generic_name", generic)
            yield {
                "id": medicine_id(version, brand_c, generic_c, strength, form, maker),
                "brand_name": brand_c,
                "generic_name": generic_c,
                "strength": _clip("strength", strength) or None,
                "dosage_form": _clip("dosage_form", form) or None,
                "manufacturer": _clip("manufacturer", maker) or None,
                "country": "BD",
                "source": f"{SOURCE_NAME}:{version}"[:120],
                "source_reference": None,
                "normalized_search_text": normalize_for_match(f"{brand_c} {generic_c}"),
                "active": True,
            }


async def seed_medicines(
    session_factory: async_sessionmaker[AsyncSession],
    *,
    path: Path = DATA_FILE,
    version: str = DATASET_VERSION,
) -> int:
    """Load ``path`` for ``version``. Returns the number of rows written (0 if skipped)."""
    source = f"{SOURCE_NAME}:{version}"[:120]
    async with session_factory() as session:
        already = await session.scalar(select(exists().where(MedicineMaster.source == source)))
    if already:
        return 0

    loaded = 0
    async with session_factory() as session, session.begin():
        batch: list[dict] = []
        for row in iter_medicine_rows(path, version):
            batch.append(row)
            if len(batch) >= BATCH_SIZE:
                await session.execute(
                    pg_insert(MedicineMaster)
                    .values(batch)
                    .on_conflict_do_nothing(index_elements=[MedicineMaster.id])
                )
                loaded += len(batch)
                batch = []
        if batch:
            await session.execute(
                pg_insert(MedicineMaster)
                .values(batch)
                .on_conflict_do_nothing(index_elements=[MedicineMaster.id])
            )
            loaded += len(batch)
    return loaded


async def _main() -> int:
    from app.db import async_session_factory, engine

    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s: %(message)s")
    try:
        written = await seed_medicines(async_session_factory)
    finally:
        await engine.dispose()
    if written:
        logger.info("Loaded %d medicine rows from dataset %s.", written, DATASET_VERSION)
    else:
        logger.info("Dataset %s is already loaded; nothing to do.", DATASET_VERSION)
    return 0


if __name__ == "__main__":
    sys.exit(asyncio.run(_main()))
