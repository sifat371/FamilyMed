"""Failures of the app, so that they can be repaired.

Anybody may send one: a failure before signing in matters too. So nothing about the sender
is kept, everything has a fixed shape and size, and the table cannot grow without end.
"""

import hashlib
from datetime import UTC, datetime
from typing import Annotated

from fastapi import APIRouter, Depends, status
from pydantic import BaseModel, ConfigDict, Field, StringConstraints
from sqlalchemy import func, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.db import get_db_session
from app.problems.models import ProblemReport

MOST_KINDS = 1000
MOST_TIMES = 1_000_000_000

router = APIRouter(tags=["problems"])

# A place in the program, never a sentence: "Class.method (package:familymed/a.dart:12:3)".
Frame = Annotated[
    str,
    StringConstraints(
        max_length=240,
        pattern=r"^[A-Za-z0-9_$<>.,=\[\]+*/%~&|^ -]{1,120} "
        r"\((package|dart):[A-Za-z0-9_./-]+(:\d+){0,2}\)$",
    ),
]


class ProblemIn(BaseModel):
    model_config = ConfigDict(extra="forbid")

    app_version: Annotated[str, StringConstraints(pattern=r"^[0-9.+]{1,20}$")]
    kind: Annotated[str, StringConstraints(pattern=r"^[A-Za-z0-9_$<>, ?]{1,80}$")]
    stack: Annotated[list[Frame], Field(max_length=30)]
    times: Annotated[int, Field(ge=1, le=1000)] = 1


@router.post("/problems", status_code=status.HTTP_204_NO_CONTENT)
async def report_problem(
    problem: ProblemIn, session: Annotated[AsyncSession, Depends(get_db_session)]
) -> None:
    now = datetime.now(UTC)
    stack = "\n".join(problem.stack)
    fingerprint = hashlib.sha256(
        "\n".join([problem.app_version, problem.kind, stack]).encode()
    ).hexdigest()
    known = await session.get(ProblemReport, fingerprint)
    if known is None:
        kinds = await session.scalar(select(func.count()).select_from(ProblemReport))
        if (kinds or 0) >= MOST_KINDS:
            return
    await session.execute(
        insert(ProblemReport)
        .values(
            fingerprint=fingerprint,
            app_version=problem.app_version,
            kind=problem.kind,
            stack=stack,
            times=problem.times,
            first_seen=now,
            last_seen=now,
        )
        .on_conflict_do_update(
            index_elements=[ProblemReport.fingerprint],
            set_={
                "times": func.least(ProblemReport.times + problem.times, MOST_TIMES),
                "last_seen": now,
            },
        )
    )
    await session.commit()
