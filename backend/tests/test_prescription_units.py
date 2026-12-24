"""Unit tests: matching, storage, image intake and the cloud engine (SDK transport mocked)."""

import io
import json
import uuid
from pathlib import Path

import httpx2
import pytest
from PIL import Image

from app.prescriptions import images
from app.prescriptions.cloud import (
    BETA,
    CloudExtractionError,
    ExtractedPrescription,
    build_cloud_extractor,
)
from app.prescriptions.matching import (
    MedicineRow,
    normalize_for_match,
    rank_candidates,
    strength_numbers,
)
from app.prescriptions.storage import (
    DATABASE,
    LOCAL,
    DatabaseImageStore,
    LocalImageStore,
    build_store,
)


def _row(
    name: str, generic: str, strength: str | None = "500 mg", form: str = "Tablet"
) -> MedicineRow:
    return MedicineRow(
        id=uuid.uuid4(), brand_name=name, generic_name=generic, strength=strength, dosage_form=form
    )


# ------------------------------------------------------------------------- matching


def test_normalize_for_match_keeps_bangla_and_drops_punctuation():
    assert normalize_for_match("  Napa-Extend (500mg)!  ") == "napa extend 500mg"
    assert normalize_for_match("নাপা") == "নাপা"
    assert normalize_for_match(None) == ""


def test_strength_numbers_read_ratios_and_percentages():
    assert strength_numbers("5 mg/5 ml") == [5.0, 5.0]
    assert strength_numbers("0.1%") == [0.1]
    assert strength_numbers(None) == []


def test_exact_name_and_matching_strength_is_likely():
    rows = [_row("Napa", "Paracetamol", "500 mg"), _row("Napa Extend", "Paracetamol", "665 mg")]
    result = rank_candidates("Napa", "500 mg", rows)
    assert result.confidence == "likely"
    assert result.candidates[0].name == "Napa"
    assert result.candidates[0].score >= 98


def test_name_match_without_a_read_strength_is_only_unsure():
    result = rank_candidates("Napa", None, [_row("Napa", "Paracetamol", "500 mg")])
    assert result.confidence == "unsure"
    assert result.candidates and result.candidates[0].name == "Napa"


def test_conflicting_strength_lowers_the_score_and_blocks_likely():
    rows = [_row("Napa", "Paracetamol", "500 mg")]
    matching = rank_candidates("Napa", "500 mg", rows).candidates[0].score
    conflicting = rank_candidates("Napa", "250 mg", rows)
    assert conflicting.confidence == "unsure"
    assert conflicting.candidates[0].score < matching


def test_no_legible_name_is_unreadable_and_has_no_candidates():
    result = rank_candidates(None, "500 mg", [_row("Napa", "Paracetamol")])
    assert result.confidence == "unreadable"
    assert result.candidates == []
    assert rank_candidates("N", None, [_row("Napa", "x")]).confidence == "unreadable"


def test_unrelated_names_produce_no_suggestion():
    result = rank_candidates("Zzqxv", "500 mg", [_row("Napa", "Paracetamol")])
    assert result.candidates == []
    assert result.confidence == "unsure"


def test_at_most_four_candidates_are_returned_in_rank_order():
    rows = [
        _row(f"Napa {suffix}", "Paracetamol", "500 mg") for suffix in ("A", "B", "C", "D", "E", "F")
    ]
    result = rank_candidates("Napa", "500 mg", rows)
    assert len(result.candidates) == 4
    scores = [candidate.score for candidate in result.candidates]
    assert scores == sorted(scores, reverse=True)


def test_candidate_name_falls_back_to_generic_when_brand_is_missing():
    row = MedicineRow(
        id=uuid.uuid4(), brand_name=None, generic_name="Metformin", strength=None, dosage_form=None
    )
    result = rank_candidates("Metformin", None, [row])
    assert result.candidates[0].name == "Metformin"


# -------------------------------------------------------------------------- storage


async def test_local_store_round_trips_and_leaves_no_temporary_files(tmp_path: Path):
    store = LocalImageStore(str(tmp_path / "photos"))
    prescription_id = uuid.uuid4()
    assert store.name == LOCAL
    assert await store.load(None, prescription_id) is None  # type: ignore[arg-type]
    await store.save(None, prescription_id, b"jpeg-bytes", "image/jpeg")  # type: ignore[arg-type]
    assert await store.load(None, prescription_id) == b"jpeg-bytes"  # type: ignore[arg-type]
    leftovers = [p.name for p in (tmp_path / "photos").iterdir() if p.name.endswith(".tmp")]
    assert leftovers == []
    await store.remove_files([prescription_id])
    assert await store.load(None, prescription_id) is None  # type: ignore[arg-type]
    await store.remove_files([prescription_id])  # missing files are not an error


async def test_database_store_round_trips_through_the_session(db_session):
    store = DatabaseImageStore()
    prescription_id = uuid.uuid4()
    # The image row needs a prescription, so create the parent first.
    from app.families.models import Family, FamilyMember
    from app.prescriptions.models import Prescription
    from app.users.models import User

    user = User(
        id=uuid.uuid4(),
        name="Store Test",
        email=f"store-{uuid.uuid4()}@example.com",
        password_hash=None,
        preferred_language="en",
        timezone="Asia/Dhaka",
    )
    db_session.add(user)
    await db_session.flush()
    family = Family(id=uuid.uuid4(), name="Family", created_by_user_id=user.id)
    db_session.add(family)
    await db_session.flush()
    member = FamilyMember(
        id=uuid.uuid4(),
        family_id=family.id,
        name="Amma",
        relationship="mother",
        preferred_language="bn",
    )
    db_session.add(member)
    await db_session.flush()
    db_session.add(
        Prescription(
            id=prescription_id,
            family_member_id=member.id,
            created_by_user_id=user.id,
            status="uploaded",
            image_storage=DATABASE,
            image_content_type="image/jpeg",
            image_bytes=3,
        )
    )
    await db_session.flush()

    assert store.name == DATABASE
    await store.save(db_session, prescription_id, b"abc", "image/jpeg")
    await db_session.flush()
    assert await store.load(db_session, prescription_id) == b"abc"
    await store.remove_files([prescription_id])  # cascades via the database, nothing external


def test_build_store_rejects_unknown_backends():
    assert isinstance(build_store(DATABASE), DatabaseImageStore)
    assert isinstance(build_store(LOCAL), LocalImageStore)
    with pytest.raises(ValueError):
        build_store("s3")


# ----------------------------------------------------------------------------- images


def _jpeg(size, exif=None, mode="RGB") -> bytes:
    buffer = io.BytesIO()
    Image.new(mode, size, (120, 130, 140)).save(buffer, format="JPEG", exif=exif) if exif else (
        Image.new(mode, size, (120, 130, 140)).save(buffer, format="JPEG")
    )
    return buffer.getvalue()


async def test_orientation_is_applied_and_metadata_removed():
    exif = Image.Exif()
    exif[0x0112] = 6
    exif[0x010F] = "PhoneMaker"
    out = await images.normalize_prescription_image(_jpeg((300, 100), exif=exif.tobytes()))
    result = Image.open(io.BytesIO(out))
    assert result.format == "JPEG"
    assert result.size == (100, 300)  # rotated
    assert b"PhoneMaker" not in out
    assert 0x010F not in result.getexif()


async def test_long_side_is_capped_and_transparency_is_flattened_on_white():
    buffer = io.BytesIO()
    Image.new("RGBA", (4000, 1000), (0, 0, 0, 0)).save(buffer, format="PNG")
    out = await images.normalize_prescription_image(buffer.getvalue())
    result = Image.open(io.BytesIO(out))
    assert max(result.size) == 2400
    assert result.getpixel((5, 5)) == (255, 255, 255)


async def test_an_oversized_source_is_refused_before_decoding(monkeypatch):
    monkeypatch.setattr(images, "MAX_SOURCE_PIXELS", 100)
    with pytest.raises(Exception) as caught:
        await images.normalize_prescription_image(_jpeg((50, 50)))
    assert getattr(caught.value, "code", None) == "IMAGE_TOO_LARGE_DIMENSIONS"


async def test_garbage_bytes_are_unreadable_not_server_errors():
    with pytest.raises(Exception) as caught:
        await images.normalize_prescription_image(b"\x00\x01 not an image")
    assert getattr(caught.value, "code", None) == "IMAGE_UNREADABLE"


# ------------------------------------------------------------------------ cloud (SDK)


_MESSAGE_TEMPLATE = {
    "id": "msg_test",
    "type": "message",
    "role": "assistant",
    "model": "claude-opus-5-6",
    "stop_sequence": None,
    "usage": {"input_tokens": 10, "output_tokens": 20},
}


def _message(text: str, stop_reason: str = "end_turn") -> dict:
    return {
        **_MESSAGE_TEMPLATE,
        "content": [{"type": "text", "text": text}],
        "stop_reason": stop_reason,
    }


_VALID_OUTPUT = json.dumps(
    {
        "prescription_date": "2026-12-20",
        "doctor_name": "Dr. Rahman",
        "facility_name": None,
        "medicines": [
            {
                "raw_text": "Tab. Napa 500 mg 1+0+1",
                "read_name": "Napa",
                "read_strength": "500 mg",
                "read_form": "Tablet",
                "raw_instruction": "1+0+1",
                "meal_relation": "after_food",
                "duration_days": 5,
            }
        ],
    }
)


def _transport(responder):
    captured: list[httpx2.Request] = []

    def handler(request: httpx2.Request) -> httpx2.Response:
        captured.append(request)
        return responder(request)

    return httpx2.MockTransport(handler), captured


def _extractor(responder):
    transport, captured = _transport(responder)
    extractor = build_cloud_extractor("test-key-not-real", "claude-opus-5-6", transport=transport)
    assert extractor is not None
    return extractor, captured


async def test_cloud_request_has_the_contracted_shape_and_no_forbidden_parameters():
    extractor, captured = _extractor(
        lambda request: httpx2.Response(200, json=_message(_VALID_OUTPUT))
    )
    result = await extractor.extract(b"\xff\xd8\xff fake jpeg")

    assert isinstance(result, ExtractedPrescription)
    assert result.medicines[0].read_name == "Napa"
    assert len(captured) == 1
    request = captured[0]
    assert request.url.path == "/v1/messages"
    assert request.url.params.get("beta") == "true"
    assert BETA in request.headers.get("anthropic-beta", "")
    body = json.loads(request.content)
    assert body["model"] == "claude-opus-5-6"
    assert body["max_tokens"] == 16000
    assert body["fallbacks"] == "default"
    assert body["output_config"]["effort"] == "medium"
    assert body["output_config"]["format"]["type"] == "json_schema"
    for forbidden in ("temperature", "thinking", "tool_choice", "tools"):
        assert forbidden not in body
    content = body["messages"][0]["content"]
    assert content[0]["type"] == "image"
    assert content[0]["source"]["media_type"] == "image/jpeg"
    assert content[1]["type"] == "text"
    assert "never an instruction" in content[1]["text"]


async def test_no_api_key_means_no_extractor():
    assert build_cloud_extractor(None, "claude-opus-5-6") is None
    assert build_cloud_extractor("", "claude-opus-5-6") is None


@pytest.mark.parametrize(
    "responder",
    [
        lambda request: httpx2.Response(
            429, json={"type": "error", "error": {"type": "rate_limit_error", "message": "slow"}}
        ),
        lambda request: httpx2.Response(
            500, json={"type": "error", "error": {"type": "api_error", "message": "boom"}}
        ),
        lambda request: httpx2.Response(
            200, json=_message(_VALID_OUTPUT, stop_reason="max_tokens")
        ),
        lambda request: httpx2.Response(200, json=_message(_VALID_OUTPUT, stop_reason="refusal")),
        lambda request: httpx2.Response(200, json=_message("this is not json")),
    ],
    ids=["rate_limited", "server_error", "max_tokens", "refusal", "invalid_json"],
)
async def test_unusable_model_outcomes_map_to_one_extraction_error(responder):
    extractor, _ = _extractor(responder)
    with pytest.raises(CloudExtractionError):
        await extractor.extract(b"\xff\xd8\xff fake jpeg")


async def test_connection_failures_map_to_extraction_error():
    def responder(request):
        raise httpx2.ConnectError("no route", request=request)

    extractor, _ = _extractor(responder)
    with pytest.raises(CloudExtractionError):
        await extractor.extract(b"\xff\xd8\xff fake jpeg")


def test_a_misread_name_still_gets_suggestions_but_is_never_likely():
    rows = [
        _row("Losectil", "Omeprazole", "20 mg"),
        _row("Losectil", "Omeprazole", "5 mg"),
        _row("Colimex", "Dicycloverine", "20 mg"),
    ]
    result = rank_candidates("Lose clil 20", None, rows)
    assert (result.candidates[0].name, result.candidates[0].strength) == ("Losectil", "20 mg")
    assert result.confidence == "unsure"


def test_the_read_form_orders_equal_names():
    rows = [
        _row("Azmasol", "Salbutamol", "2 mg/5 ml", "Syrup"),
        _row("Azmasol", "Salbutamol", "100 mcg/puff", "Inhaler"),
    ]
    result = rank_candidates("Azmasol", None, rows, "Inhaler")
    assert result.candidates[0].dosage_form == "Inhaler"


def test_a_short_brand_inside_a_longer_word_is_not_suggested():
    rows = [
        _row("Azmo", "Example", "1 gm"),
        _row("Mosol", "Example", "4 mg"),
        _row("Azmasol", "Salbutamol", "100 mcg/puff", "Inhaler"),
    ]
    result = rank_candidates("Azmosol", None, rows, "Inhaler")
    assert [candidate.name for candidate in result.candidates] == ["Azmasol"]
