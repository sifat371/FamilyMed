# FamilyMed: plan to closed testing

Started 2026-12-23. Integration branch: `feat/v1-closed-testing` (main + PR #15 + PR #16).

## Decisions
1. **Stay on Flutter + FastAPI.** V1 is built and tested here; a rewrite delays testing and adds no user value.
2. **Real extraction, two engines, one human-confirmed flow.**
   - *On-device (default, free, private):* Google ML Kit reads text on the phone. Only the text is parsed by our API. Good on printed prescriptions, weak on handwriting.
   - *Cloud (optional):* Claude vision (`claude-opus-5-6`) for handwriting. Off unless the owner sets an API key, and used only after the user consents for that scan.
   - Never fake a result. No key and no text means an honest "couldn't read it" plus manual entry.
3. **Suggestions come from a real medicine list** (`medicine_master`), fuzzy matched. A match is a suggestion, never a correction of what was read.
4. **Image storage** sits behind an interface: `local` for development, `database` for the free beta (Render Free has no persistent disk). This departs from the V1 spec's "no binaries in PostgreSQL"; move to object storage before a public launch.
5. Closed testing uses fictional records while hosting is on free tiers.

## Safety rules (unchanged)
Extraction never creates an active medicine. `selected` is not `confirmed`. Confirming creates a **draft**; a routine set by the user activates it. Unreadable stays unreadable. Prescription instruction (`1+0+1`) and reminder clock times are separate. No dose advice. No prescription content in logs.

## API contract (base `/api/v1`, bearer auth, standard error envelope)

`GET /capabilities` -> `{"cloud_extraction": bool}`

`GET /medicines/search?q=&limit=10` -> `[{id, brand_name, generic_name, strength, dosage_form, manufacturer}]` (q >= 2 chars, limit <= 20)

`POST /family-members/{member_id}/prescriptions` multipart: `image` (JPEG/PNG/WebP, max 8 MB), `creation_id` (client UUID, becomes the id, retry-safe) -> 201 `Prescription`

`GET /family-members/{member_id}/prescriptions` -> `[Prescription]`, newest first

`GET /prescriptions/{id}` -> `PrescriptionDetail`

`GET /prescriptions/{id}/image` -> image bytes, `Cache-Control: private, no-store`

`DELETE /prescriptions/{id}` -> 204; removes image and extractions, keeps confirmed medicines

`POST /prescriptions/{id}/extract` `{"engine": "on_device"|"cloud", "ocr_text": str|null (max 20000), "cloud_consent": bool}` -> `PrescriptionDetail`. Re-running replaces only unconfirmed extractions.
Errors: `CLOUD_EXTRACTION_UNAVAILABLE` 409, `CLOUD_CONSENT_REQUIRED` 422, `EXTRACTION_FAILED` 502, `EXTRACTION_RATE_LIMITED` 429.
Finding no medicines is a success with an empty `extractions` list.

`POST /extractions/{id}/select` `{"candidate_id": uuid|null}` -> `Extraction` (status `selected`; null = enter manually)

`POST /extractions/{id}/confirm` `{"creation_id": uuid, "display_name", "strength"|null, "dosage_form"|null, "start_date", "end_date"|null}` -> `{"extraction": Extraction, "medication": MemberMedication}`. Status is `confirmed`, or `corrected` when the values differ from the selected candidate. Idempotent for the same creation_id.

`POST /extractions/{id}/reject` -> `Extraction`

```
Prescription       {id, family_member_id, status, prescription_date|null, doctor_name|null,
                    facility_name|null, engine|null, created_at, medicine_count}
                    status: uploaded|processing|needs_review|verified|failed
PrescriptionDetail  Prescription + {extractions: [Extraction]}
Extraction         {id, prescription_id, position, raw_text, confidence: likely|unsure|unreadable,
                    status: suggested|selected|confirmed|corrected|rejected,
                    read_name|null, read_strength|null, read_form|null,
                    raw_instruction|null, meal_relation: before_food|after_food|with_food|none|unspecified,
                    duration_days|null, selected_candidate_id|null, member_medication_id|null,
                    candidates: [Candidate]}
Candidate          {id, rank, name, strength|null, dosage_form|null, generic_name|null,
                    medicine_master_id|null, score}
```
`MemberMedication` responses gain `prescription_id`, `extraction_id`, `raw_instruction`, `meal_relation` (all nullable). If the schedule API already uses other meal_relation values, keep the schedule API's values everywhere and update this file.

**Backend deviations (decided during implementation, 2026-12-23):**
- `meal_relation` uses the schedule API vocabulary. The earlier `any` is now `none`. Unknown or unwritten timing is `unspecified`, never guessed.
- `GET /capabilities` and `GET /medicines/search` require the bearer token like every other `/api/v1` route. Sign in before calling them.
- Extra error codes: `EXTRACTION_IN_PROGRESS` 409 (a cloud run is already reading this photo), `EXTRACTION_ALREADY_RESOLVED` 409, `CREATION_ID_CONFLICT` 409, `CANDIDATE_NOT_FOUND` 404, `PRESCRIPTION_NOT_FOUND` 404, `EXTRACTION_NOT_FOUND` 404, `PRESCRIPTION_IMAGE_NOT_FOUND` 404, and upload errors `IMAGE_TOO_LARGE` 413, `IMAGE_UNSUPPORTED_TYPE` / `IMAGE_UNREADABLE` / `IMAGE_EMPTY` / `IMAGE_TOO_LARGE_DIMENSIONS` 422.
- `medicine_count` counts extractions that are not rejected.
- `Extraction.status` after confirm is `confirmed` when no candidate was selected (manual entry), and `corrected` when a selected candidate was changed.
- `POST /family-members/{id}/prescriptions` with an existing `creation_id` for the same member returns the existing prescription with 201 (retry-safe).

## Work split
| Slice | Owns |
|---|---|
| A backend | `backend/**` |
| B scan flow | `mobile/lib/features/prescriptions/**`, member profile, set-routine and enable-reminders screens, router, manifest camera entries |
| C polish + release | every other mobile screen, notifications, Android build/res, icons, `docs/release/**` |
| Lead | merges, Gradle builds, emulator checks, CI, release bundle |

## Resource rules
Shared 14 GB machine. Three agents at most. Heavy commands go through `flock /tmp/familymed-heavy.lock`. Only the lead runs Gradle or an emulator, never both alongside a full swarm.

## Needs the owner
Render + Neon accounts, support email, Google OAuth client IDs, Play Console app, optional Anthropic API key, a real phone for reminder testing.

## Additions on 2026-12-24
- Schedules carry `repeat_kind` (`daily`, `weekdays`, `interval`), `weekdays` and `interval_days`. A client that does not send them for a routine that is not daily gets `409 REPEAT_REQUIRED`, so an old app cannot turn a weekly medicine into a daily one.
- `POST /doses/{id}/correct` also accepts `new_status: "pending"`: it takes back an answer and opens the dose again.
