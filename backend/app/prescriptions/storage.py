"""Prescription image storage behind one interface.

``local``: files under FAMILYMED_PRESCRIPTION_LOCAL_DIR (development).
``database``: bytes in prescription_images (free-tier beta with no persistent disk).

Each prescription records which backend holds its image, so reads keep working
even if the configured backend changes later.
"""

from __future__ import annotations

import asyncio
import os
import uuid
from pathlib import Path
from typing import Protocol
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.prescriptions.models import PrescriptionImage

LOCAL = "local"
DATABASE = "database"


class ImageStore(Protocol):
    name: str

    async def save(
        self,
        session: AsyncSession,
        prescription_id: UUID,
        content: bytes,
        content_type: str,
    ) -> None: ...

    async def load(self, session: AsyncSession, prescription_id: UUID) -> bytes | None: ...

    async def remove_files(self, prescription_ids: list[UUID]) -> None:
        """Delete files that live outside the database. Call only after commit."""
        ...


def _write_atomically(path: Path, content: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_name(f".{path.name}.{uuid.uuid4().hex}.tmp")
    with open(temp, "wb") as handle:
        handle.write(content)
        handle.flush()
        os.fsync(handle.fileno())
    os.replace(temp, path)


def _read(path: Path) -> bytes | None:
    try:
        return path.read_bytes()
    except FileNotFoundError:
        return None


def _remove(path: Path) -> None:
    path.unlink(missing_ok=True)


class LocalImageStore:
    name = LOCAL

    def __init__(self, directory: str) -> None:
        self._directory = Path(directory)

    def _path(self, prescription_id: UUID) -> Path:
        return self._directory / f"{prescription_id}.jpg"

    async def save(
        self,
        session: AsyncSession,
        prescription_id: UUID,
        content: bytes,
        content_type: str,
    ) -> None:
        await asyncio.to_thread(_write_atomically, self._path(prescription_id), content)

    async def load(self, session: AsyncSession, prescription_id: UUID) -> bytes | None:
        return await asyncio.to_thread(_read, self._path(prescription_id))

    async def remove_files(self, prescription_ids: list[UUID]) -> None:
        for prescription_id in prescription_ids:
            await asyncio.to_thread(_remove, self._path(prescription_id))


class DatabaseImageStore:
    name = DATABASE

    async def save(
        self,
        session: AsyncSession,
        prescription_id: UUID,
        content: bytes,
        content_type: str,
    ) -> None:
        # Added to the caller's transaction, so it commits or rolls back with the row.
        session.add(
            PrescriptionImage(
                prescription_id=prescription_id,
                content=content,
                content_type=content_type,
            )
        )
        await session.flush()

    async def load(self, session: AsyncSession, prescription_id: UUID) -> bytes | None:
        content = await session.scalar(
            select(PrescriptionImage.content).where(
                PrescriptionImage.prescription_id == prescription_id
            )
        )
        return bytes(content) if content is not None else None

    async def remove_files(self, prescription_ids: list[UUID]) -> None:
        # Rows are removed by the database cascade; there are no external files.
        return None


def build_store(name: str) -> ImageStore:
    if name == DATABASE:
        return DatabaseImageStore()
    if name == LOCAL:
        return LocalImageStore(get_settings().prescription_local_dir)
    raise ValueError(f"Unknown prescription storage backend: {name}")


def configured_store() -> ImageStore:
    return build_store(get_settings().prescription_storage)
