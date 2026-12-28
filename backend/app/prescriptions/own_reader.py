"""Prescription reading by an open model on FamilyMed's own server.

Talks to a llama.cpp server (OpenAI-style chat endpoint) on the private network of
infra/server/compose.yml. No photo leaves the server. The answer is untrusted data and goes
through the same schema and length limits as any other reading.
"""

from __future__ import annotations

import base64
import json

import httpx2
from pydantic import ValidationError

from app.prescriptions.cloud import PROMPT, CloudExtractionError, ExtractedPrescription

# The app waits 120 seconds for an answer; stop a little before it does.
READER_TIMEOUT_SECONDS = 105.0
# A small model can repeat itself without end. Both limits stop that.
MAX_TOKENS = 1500
MAX_MEDICINES = 20


def _answer_schema() -> dict:
    schema = ExtractedPrescription.model_json_schema()
    schema["properties"]["medicines"]["maxItems"] = MAX_MEDICINES
    schema["required"] = ["medicines"]
    # Without this a small model leaves out the separate fields and fills only raw_text.
    line = schema["$defs"]["ExtractedMedicine"]
    line["required"] = list(line["properties"])
    return schema


class OwnReader:
    def __init__(self, url: str, *, transport: httpx2.AsyncBaseTransport | None = None) -> None:
        self._url = url.rstrip("/") + "/v1/chat/completions"
        self._transport = transport

    async def extract(self, image_jpeg: bytes) -> ExtractedPrescription:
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
            async with httpx2.AsyncClient(
                timeout=READER_TIMEOUT_SECONDS, transport=self._transport
            ) as client:
                response = await client.post(self._url, json=body)
                response.raise_for_status()
            choice = response.json()["choices"][0]
            if choice["finish_reason"] != "stop":
                raise CloudExtractionError("unusable_output")
            result = ExtractedPrescription.model_validate_json(choice["message"]["content"])
        except httpx2.HTTPError:
            raise CloudExtractionError("provider_error") from None
        except (ValidationError, json.JSONDecodeError, KeyError, IndexError, TypeError):
            raise CloudExtractionError("invalid_output") from None

        # A small model says "clear" even when it is wrong. Until its accuracy is measured,
        # every name and dose it reads is a question for the person, never a certainty.
        for medicine in result.medicines:
            medicine.name_is_clear = False
            medicine.dose_is_clear = False
        return result
