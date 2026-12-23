"""Prescription photo intake: bounded reads, real decoding, EXIF-aware re-encode.

Uploads are never trusted by their declared content type. The bytes must decode
as JPEG, PNG or WebP. Output is a JPEG with the long side capped, so metadata
(including GPS tags) is dropped by the re-encode.
"""

from __future__ import annotations

import asyncio
import io

from fastapi import UploadFile
from PIL import Image, ImageOps, UnidentifiedImageError

from app.common.errors import ApiError

MAX_UPLOAD_BYTES = 8 * 1024 * 1024
MAX_SOURCE_PIXELS = 40_000_000
MAX_LONG_SIDE = 2400
JPEG_QUALITY = 85
_CHUNK = 64 * 1024
_ALLOWED_FORMATS = frozenset({"JPEG", "PNG", "WEBP"})


def _too_large() -> ApiError:
    return ApiError(413, "IMAGE_TOO_LARGE", "The photo is larger than 8 MB.")


async def read_upload_bounded(upload: UploadFile, limit: int = MAX_UPLOAD_BYTES) -> bytes:
    """Read at most ``limit`` bytes; reject as soon as the limit is exceeded."""
    buffer = bytearray()
    while True:
        chunk = await upload.read(_CHUNK)
        if not chunk:
            break
        buffer.extend(chunk)
        if len(buffer) > limit:
            raise _too_large()
    if not buffer:
        raise ApiError(422, "IMAGE_EMPTY", "The photo is empty.")
    return bytes(buffer)


def _decode_and_reencode(raw: bytes) -> bytes:
    try:
        with Image.open(io.BytesIO(raw)) as probe:
            file_format = probe.format
            width, height = probe.size
    except (UnidentifiedImageError, OSError, ValueError, SyntaxError):
        raise ApiError(422, "IMAGE_UNREADABLE", "The photo could not be read.") from None
    if file_format not in _ALLOWED_FORMATS:
        raise ApiError(
            422,
            "IMAGE_UNSUPPORTED_TYPE",
            "Use a JPEG, PNG or WebP photo.",
        )
    if width <= 0 or height <= 0 or width * height > MAX_SOURCE_PIXELS:
        raise ApiError(422, "IMAGE_TOO_LARGE_DIMENSIONS", "The photo dimensions are too large.")

    try:
        with Image.open(io.BytesIO(raw)) as source:
            source.load()
            # Apply the camera's rotation before the EXIF block is discarded.
            oriented = ImageOps.exif_transpose(source) or source
            if oriented.mode in ("RGBA", "LA", "P") or "transparency" in oriented.info:
                rgba = oriented.convert("RGBA")
                background = Image.new("RGB", rgba.size, (255, 255, 255))
                background.paste(rgba, mask=rgba.split()[-1])
                image = background
            else:
                image = oriented.convert("RGB")
            image.thumbnail((MAX_LONG_SIDE, MAX_LONG_SIDE), Image.Resampling.LANCZOS)
            output = io.BytesIO()
            # No exif/icc arguments: the saved JPEG carries no metadata, including GPS.
            image.save(output, format="JPEG", quality=JPEG_QUALITY, optimize=True)
    except (UnidentifiedImageError, OSError, ValueError, SyntaxError, Image.DecompressionBombError):
        raise ApiError(422, "IMAGE_UNREADABLE", "The photo could not be read.") from None
    return output.getvalue()


async def normalize_prescription_image(raw: bytes) -> bytes:
    """Decode and re-encode off the event loop."""
    return await asyncio.to_thread(_decode_and_reencode, raw)
