"""Production start: migrate, load the medicine list, then serve, in one process.

A sleeping free server repeats this on every wake while someone waits, and starting
Python once instead of three times is most of that wait. A failed migration stops the
start, so the API never runs against the wrong schema. V1 assumes one instance.
"""

import asyncio
import logging
import os
from pathlib import Path

import uvicorn
from alembic import command
from alembic.config import Config

from app.db import async_session_factory, engine
from app.medications.seed import seed_medicines

logger = logging.getLogger("familymed.serve")
ALEMBIC_INI = Path(__file__).parent.parent / "alembic.ini"


async def _load_medicines() -> None:
    try:
        written = await seed_medicines(async_session_factory)
        logger.info("Medicine list ready; %d rows written.", written)
    except Exception:
        # Search is then empty and typing a name still works. No query values in the log.
        logger.error("Medicine list could not be loaded; search will be empty.")
    finally:
        # These connections belong to this event loop, not to the server's.
        await engine.dispose()


def main() -> None:
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s: %(message)s")
    command.upgrade(Config(str(ALEMBIC_INI)), "head")
    asyncio.run(_load_medicines())
    uvicorn.run("app.main:app", host="0.0.0.0", port=int(os.environ.get("PORT", "10000")))


if __name__ == "__main__":
    main()
