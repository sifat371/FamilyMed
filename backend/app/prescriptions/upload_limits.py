"""Body-size guard for the prescription upload route, applied before multipart parsing.

* A declared Content-Length above the cap is refused with 413 before the body is read.
* A request without Content-Length (chunked) is counted while it streams. Past the cap the
  body read is stopped and 413 is sent instead of whatever the app would have produced.

The guard applies only to POST requests on the upload path, so other routes are unaffected.
"""

from __future__ import annotations

import json
import re
from collections.abc import MutableMapping
from typing import Any

from starlette.types import ASGIApp, Message, Receive, Scope, Send

from app.common.errors import ApiError
from app.prescriptions.images import MAX_UPLOAD_BYTES

# Image bytes plus multipart framing (creation_id field, boundaries, part headers).
MULTIPART_OVERHEAD_BYTES = 64 * 1024
UPLOAD_BODY_LIMIT = MAX_UPLOAD_BYTES + MULTIPART_OVERHEAD_BYTES
UPLOAD_PATH = re.compile(r"^/api/v1/family-members/[^/]+/prescriptions/?$")


class _BodyTooLarge(Exception):
    pass


def _too_large_body() -> bytes:
    error = ApiError(413, "IMAGE_TOO_LARGE", "The photo is larger than 8 MB.")
    return json.dumps(error.payload()).encode("utf-8")


class UploadBodyLimitMiddleware:
    def __init__(self, app: ASGIApp, limit: int = UPLOAD_BODY_LIMIT) -> None:
        self.app = app
        self.limit = limit

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if not self._guards(scope):
            await self.app(scope, receive, send)
            return

        declared = self._declared_length(scope)
        if declared is not None and declared > self.limit:
            await self._reject(send)
            return

        state = {"seen": 0, "rejected": False, "started": False}

        async def counting_receive() -> Message:
            message = await receive()
            if message["type"] == "http.request":
                state["seen"] += len(message.get("body", b""))
                if state["seen"] > self.limit:
                    state["rejected"] = True
                    raise _BodyTooLarge
            return message

        async def guarded_send(message: Message) -> None:
            # Once the request is rejected, the app's own response must not reach the client.
            if state["rejected"]:
                return
            if message["type"] == "http.response.start":
                state["started"] = True
            await send(message)

        try:
            await self.app(scope, counting_receive, guarded_send)
        except _BodyTooLarge:
            pass
        if state["rejected"] and not state["started"]:
            await self._reject(send)

    @staticmethod
    def _guards(scope: Scope) -> bool:
        return (
            scope["type"] == "http"
            and scope["method"] == "POST"
            and UPLOAD_PATH.match(scope["path"]) is not None
        )

    @staticmethod
    def _declared_length(scope: Scope) -> int | None:
        for name, value in scope.get("headers", []):
            if name == b"content-length":
                try:
                    return int(value.decode("latin-1").strip())
                except ValueError:
                    return None
        return None

    @staticmethod
    async def _reject(send: Send) -> None:
        body = _too_large_body()
        headers: list[tuple[bytes, bytes]] = [
            (b"content-type", b"application/json"),
            (b"content-length", str(len(body)).encode("ascii")),
            (b"cache-control", b"no-store"),
        ]
        start: MutableMapping[str, Any] = {
            "type": "http.response.start",
            "status": 413,
            "headers": headers,
        }
        await send(start)
        await send({"type": "http.response.body", "body": body, "more_body": False})


__all__ = ["UploadBodyLimitMiddleware", "UPLOAD_BODY_LIMIT"]
