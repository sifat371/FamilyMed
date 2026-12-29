"""The reader on FamilyMed's own server. No model runs here; answers are made up."""

import json
from uuid import uuid4

import httpx
import pytest

from app.config import get_settings
from app.prescriptions import cloud
from app.prescriptions.cloud import (
    CloudExtractionError,
    ExtractedMedicine,
    ExtractedPrescription,
)
from app.prescriptions.matching import CandidateMatch, MatchResult
from app.prescriptions.own_reader import OwnReader, tidy
from app.prescriptions.parser import ParsedMedicine
from app.prescriptions.service import _cloud_results_as_parsed, is_medicine_line

LINE = {
    "read_name": "Napa",
    "read_strength": "500 mg",
    "raw_instruction": "1+0+1",
    "name_is_clear": True,
    "dose_is_clear": True,
}


def _reader(handler) -> OwnReader:
    return OwnReader("http://reader:8080/", transport=httpx.MockTransport(handler))


def _answer(content: str, finish: str = "stop") -> httpx.Response:
    return httpx.Response(
        200, json={"choices": [{"finish_reason": finish, "message": {"content": content}}]}
    )


async def test_reads_and_never_claims_certainty():
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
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
        (httpx.Response(503), "provider_error"),
        (_answer("not json"), "invalid_output"),
        (httpx.Response(200, json={"choices": []}), "invalid_output"),
        (_answer('{"medicines": []}', finish="length"), "unusable_output"),
    ],
)
async def test_a_bad_answer_is_an_error_not_a_result(response, reason):
    with pytest.raises(CloudExtractionError, match=reason):
        await _reader(lambda _request: response).extract(b"jpeg")


async def test_unreachable_reader_is_an_error():
    def handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectError("down", request=request)

    with pytest.raises(CloudExtractionError, match="provider_error"):
        await _reader(handler).extract(b"jpeg")


async def test_food_timing_that_is_not_written_is_dropped():
    lines = [
        LINE | {"raw_text": "Tab. Napa 500 mg 1+0+1", "meal_relation": "after_food"},
        LINE | {"raw_text": "Tab. Napa 1+0+1 খাবার আগে", "meal_relation": "after_food"},
    ]
    answer = _answer(json.dumps({"medicines": lines}))
    result = await _reader(lambda _request: answer).extract(b"jpeg")
    assert [m.meal_relation for m in result.medicines] == ["unspecified", "before_food"]


@pytest.mark.parametrize(
    ("line", "expected"),
    [
        ({"read_name": "Tab. Napa 500 mg"}, ("Napa", "500 mg", "Tablet", None)),
        ({"read_name": "Cef-3", "read_strength": "200"}, ("Cef-3", "200", None, None)),
        ({"read_name": "Seclo", "raw_instruction": "o+O+1"}, ("Seclo", None, None, "0+0+1")),
        ({"read_name": "Seclo", "raw_instruction": "to+go"}, ("Seclo", None, None, "to+go")),
    ],
)
def test_tidy_moves_values_to_their_own_field(line, expected):
    medicine = ExtractedMedicine(**line)
    tidy(medicine)
    assert (
        medicine.read_name,
        medicine.read_strength,
        medicine.read_form,
        medicine.raw_instruction,
    ) == expected


@pytest.mark.parametrize(
    ("item", "score", "kept"),
    [
        (ParsedMedicine("Take rest", "Take rest"), 60, False),
        (ParsedMedicine("CBC", "CBC"), 99, False),
        (ParsedMedicine("প্রচুর পানি পান করবেন", "প্রচুর"), None, False),
        (ParsedMedicine("Napa", "Napa"), 100, True),
        (ParsedMedicine("Qwxz 1+0+1", "Qwxz"), None, True),
        (ParsedMedicine("scribble", None), None, True),
    ],
)
def test_advice_is_left_out_but_a_possible_medicine_never_is(item, score, kept):
    found = [CandidateMatch(uuid4(), "x", None, None, None, score)] if score else []
    assert is_medicine_line(item, MatchResult(found, "unsure")) is kept


def test_the_only_reader_is_our_own(monkeypatch):
    """A key for an AI company must not be able to send a photo anywhere."""
    monkeypatch.setenv("FAMILYMED_ANTHROPIC_API_KEY", "not-a-real-key")
    monkeypatch.setenv("FAMILYMED_READER_URL", "")
    get_settings.cache_clear()
    try:
        assert cloud.get_cloud_extractor() is None
        monkeypatch.setenv("FAMILYMED_READER_URL", "http://reader:8080")
        get_settings.cache_clear()
        assert isinstance(cloud.get_cloud_extractor(), OwnReader)
    finally:
        get_settings.cache_clear()


@pytest.mark.parametrize(("clear", "expected"), [(True, "before_food"), (False, "unspecified")])
def test_food_timing_is_filled_in_only_when_the_dose_is_clear(clear, expected):
    line = ExtractedMedicine(
        read_name="Napa",
        raw_instruction="1+0+1 before meal",
        meal_relation="before_food",
        dose_is_clear=clear,
    )
    [item] = _cloud_results_as_parsed(ExtractedPrescription(medicines=[line]))
    assert item.meal_relation == expected
    assert "before meal" in item.raw_instruction
