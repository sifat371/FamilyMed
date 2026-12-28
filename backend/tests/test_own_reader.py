"""The reader on FamilyMed's own server. No model runs here; answers are made up."""

import json

import httpx2
import pytest

from app.config import get_settings
from app.prescriptions import cloud
from app.prescriptions.cloud import CloudExtractionError
from app.prescriptions.own_reader import OwnReader

LINE = {
    "read_name": "Napa",
    "read_strength": "500 mg",
    "raw_instruction": "1+0+1",
    "name_is_clear": True,
    "dose_is_clear": True,
}


def _reader(handler) -> OwnReader:
    return OwnReader("http://reader:8080/", transport=httpx2.MockTransport(handler))


def _answer(content: str, finish: str = "stop") -> httpx2.Response:
    return httpx2.Response(
        200, json={"choices": [{"finish_reason": finish, "message": {"content": content}}]}
    )


async def test_reads_and_never_claims_certainty():
    seen = {}

    def handler(request: httpx2.Request) -> httpx2.Response:
        seen["url"] = str(request.url)
        seen["body"] = json.loads(request.content)
        return _answer(json.dumps({"medicines": [LINE]}))

    result = await _reader(handler).extract(b"jpeg")

    assert seen["url"] == "http://reader:8080/v1/chat/completions"
    assert seen["body"]["response_format"]["type"] == "json_schema"
    schema = seen["body"]["response_format"]["json_schema"]["schema"]
    assert "read_name" in schema["$defs"]["ExtractedMedicine"]["required"]
    medicine = result.medicines[0]
    assert (medicine.read_name, medicine.raw_instruction) == ("Napa", "1+0+1")
    assert not medicine.name_is_clear
    assert not medicine.dose_is_clear


@pytest.mark.parametrize(
    ("response", "reason"),
    [
        (httpx2.Response(503), "provider_error"),
        (_answer("not json"), "invalid_output"),
        (httpx2.Response(200, json={"choices": []}), "invalid_output"),
        (_answer('{"medicines": []}', finish="length"), "unusable_output"),
    ],
)
async def test_a_bad_answer_is_an_error_not_a_result(response, reason):
    with pytest.raises(CloudExtractionError, match=reason):
        await _reader(lambda _request: response).extract(b"jpeg")


async def test_unreachable_reader_is_an_error():
    def handler(request: httpx2.Request) -> httpx2.Response:
        raise httpx2.ConnectError("down", request=request)

    with pytest.raises(CloudExtractionError, match="provider_error"):
        await _reader(handler).extract(b"jpeg")


def test_own_reader_comes_before_an_outside_provider(monkeypatch):
    monkeypatch.setenv("FAMILYMED_READER_URL", "http://reader:8080")
    monkeypatch.setenv("FAMILYMED_ANTHROPIC_API_KEY", "not-a-real-key")
    get_settings.cache_clear()
    try:
        assert isinstance(cloud.get_cloud_extractor(), OwnReader)
    finally:
        get_settings.cache_clear()
