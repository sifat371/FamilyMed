"""Prescription reading by an open model on FamilyMed's own server.

Talks to a llama.cpp server (OpenAI-style chat endpoint) on the private network of
infra/server/compose.yml. No photo leaves the server. The answer is untrusted data and goes
through the same schema and length limits as any other reading.
"""

from __future__ import annotations

import base64
import json
import re

import httpx
from pydantic import ValidationError

from app.prescriptions.cloud import (
    PROMPT,
    CloudExtractionError,
    ExtractedMedicine,
    ExtractedPrescription,
)
from app.prescriptions.parser import split_name, written_meal_relation

# The app waits 120 seconds for an answer; stop a little before it does.
READER_TIMEOUT_SECONDS = 105.0
# Nobody waits on the line for a queued photo, so a busy computer may take longer.
QUEUE_TIMEOUT_SECONDS = 300.0
# A small model can repeat itself without end. Both limits stop that.
MAX_TOKENS = 1500
MAX_MEDICINES = 20


# "o+o+1": a zero read as a letter, only where a dose pattern leaves no other meaning.
_LETTER_ZERO = re.compile(r"(?<![^\W_])[oO](?=\s*\+)|(?<=\+)(\s*)[oO](?![^\W_])")


def tidy(medicine: ExtractedMedicine) -> None:
    """Correct what a small model gets wrong in a way that plain rules can see."""
    name, strength, form = split_name(medicine.read_name)
    if name:  # The name still held "Tab." or the strength.
        medicine.read_name = name
        medicine.read_strength = medicine.read_strength or strength
        medicine.read_form = medicine.read_form or form
    if medicine.raw_instruction:
        medicine.raw_instruction = _LETTER_ZERO.sub(r"\g<1>0", medicine.raw_instruction)
    # The model often answers "after food" when the paper says nothing about food.
    medicine.meal_relation = written_meal_relation(
        f"{medicine.raw_text or ''} {medicine.raw_instruction or ''}"
    )
    # A small model says "clear" even when it is wrong. Until its accuracy is measured on real
    # handwriting, every name and dose is a question for the person, never a certainty.
    medicine.name_is_clear = False
    medicine.dose_is_clear = False


def _answer_schema() -> dict:
    schema = ExtractedPrescription.model_json_schema()
    schema["properties"]["medicines"]["maxItems"] = MAX_MEDICINES
    schema["required"] = ["medicines"]
    # Without this a small model leaves out the separate fields and fills only raw_text.
    line = schema["$defs"]["ExtractedMedicine"]
    line["required"] = list(line["properties"])
    return schema


class OwnReader:
    def __init__(
        self,
        url: str,
        *,
        timeout: float = READER_TIMEOUT_SECONDS,
        transport: httpx.AsyncBaseTransport | None = None,
    ) -> None:
        self._url = url.rstrip("/") + "/v1/chat/completions"
        self._timeout = timeout
        self._transport = transport

    async def extract(self, image_jpeg: bytes) -> ExtractedPrescription:
        result = await self.read(image_jpeg)
        for medicine in result.medicines:
            tidy(medicine)
        return result

    async def read(self, image_jpeg: bytes) -> ExtractedPrescription:
        """The model's bare answer. Only for measuring; the app must use `extract`."""
        encoded = base64.standard_b64encode(image_jpeg).decode("ascii")
        body = {
            "temperature": 0,
            "max_tokens": MAX_TOKENS,
            "chat_template_kwargs": {"enable_thinking": False},
            "response_format": {
                "type": "json_schema",
                "json_schema": {"name": "prescription", "schema": _answer_schema()},
            },
            "messages": [
                {
                    "role": "user",
                    "content": [
                        {
                            "type": "image_url",
                            "image_url": {"url": f"data:image/jpeg;base64,{encoded}"},
                        },
                        {"type": "text", "text": PROMPT},
                    ],
                }
            ],
        }
        try:
            async with httpx.AsyncClient(
                timeout=self._timeout, transport=self._transport
            ) as client:
                response = await client.post(self._url, json=body)
                response.raise_for_status()
            choice = response.json()["choices"][0]
            if choice["finish_reason"] != "stop":
                raise CloudExtractionError("unusable_output")
            result = ExtractedPrescription.model_validate_json(choice["message"]["content"])
        except httpx.HTTPError:
            raise CloudExtractionError("provider_error") from None
        except (ValidationError, json.JSONDecodeError, KeyError, IndexError, TypeError):
            raise CloudExtractionError("invalid_output") from None

        return result
