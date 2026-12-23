import json

import httpx

from app.main import app
from app.prescriptions.upload_limits import UPLOAD_BODY_LIMIT, UploadBodyLimitMiddleware

UPLOAD = "/api/v1/family-members/11111111-1111-1111-1111-111111111111/prescriptions"


class _Recorder:
    def __init__(self, body_chunks: list[bytes]) -> None:
        self.chunks = body_chunks
        self.reads = 0
        self.called = False

    async def app(self, scope, receive, send):
        self.called = True
        while True:
            message = await receive()
            self.reads += 1
            if message["type"] != "http.request" or not message.get("more_body", False):
                break
        await send({"type": "http.response.start", "status": 201, "headers": []})
        await send({"type": "http.response.body", "body": b"ok"})


def _scope(path: str, method: str = "POST", headers: list[tuple[bytes, bytes]] | None = None):
    return {"type": "http", "method": method, "path": path, "headers": headers or []}


async def _drive(middleware, scope, chunks: list[bytes]):
    queue = [
        {"type": "http.request", "body": chunk, "more_body": index < len(chunks) - 1}
        for index, chunk in enumerate(chunks)
    ] or [{"type": "http.request", "body": b"", "more_body": False}]
    sent: list[dict] = []

    async def receive():
        return queue.pop(0) if queue else {"type": "http.disconnect"}

    async def send(message):
        sent.append(message)

    await middleware(scope, receive, send)
    return sent


async def test_declared_length_over_limit_is_refused_before_the_app_runs():
    recorder = _Recorder([])
    middleware = UploadBodyLimitMiddleware(recorder.app, limit=1024)
    scope = _scope(UPLOAD, headers=[(b"content-length", b"5000")])
    sent = await _drive(middleware, scope, [b"x"])
    assert not recorder.called
    assert sent[0]["status"] == 413
    body = json.loads(sent[1]["body"])
    assert "IMAGE_TOO_LARGE" in json.dumps(body)


async def test_streamed_body_without_content_length_is_cut_off_at_the_cap():
    recorder = _Recorder([])
    middleware = UploadBodyLimitMiddleware(recorder.app, limit=1024)
    scope = _scope(UPLOAD)
    sent = await _drive(middleware, scope, [b"a" * 600, b"b" * 600])
    assert sent[0]["status"] == 413
    assert all(message.get("status") != 201 for message in sent)
    assert len(sent) == 2


async def test_body_under_the_cap_reaches_the_app_unchanged():
    recorder = _Recorder([])
    middleware = UploadBodyLimitMiddleware(recorder.app, limit=1024)
    scope = _scope(UPLOAD, headers=[(b"content-length", b"10")])
    sent = await _drive(middleware, scope, [b"a" * 10])
    assert recorder.called
    assert sent[0]["status"] == 201


async def test_other_routes_and_methods_are_not_guarded():
    recorder = _Recorder([])
    middleware = UploadBodyLimitMiddleware(recorder.app, limit=10)
    sent = await _drive(
        middleware, _scope("/api/v1/prescriptions/x/image", method="POST"), [b"a" * 100]
    )
    assert recorder.called and sent[0]["status"] == 201
    recorder2 = _Recorder([])
    middleware2 = UploadBodyLimitMiddleware(recorder2.app, limit=10)
    sent2 = await _drive(middleware2, _scope(UPLOAD, method="GET"), [b"a" * 100])
    assert recorder2.called and sent2[0]["status"] == 201


def test_limit_allows_eight_megabytes_plus_multipart_framing():
    assert UPLOAD_BODY_LIMIT > 8 * 1024 * 1024
    assert UPLOAD_BODY_LIMIT < 9 * 1024 * 1024


async def test_real_app_refuses_oversized_declared_upload_with_413():
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        response = await client.post(
            UPLOAD,
            content=b"x",
            headers={
                "content-length": str(UPLOAD_BODY_LIMIT + 1),
                "content-type": "multipart/form-data; boundary=zz",
            },
        )
    assert response.status_code == 413
    assert (
        response.json()["error"]["code"] == "IMAGE_TOO_LARGE" or "IMAGE_TOO_LARGE" in response.text
    )
