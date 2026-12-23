# Bangladesh medicine list (`bd_medicines_v1.csv.gz`)

- **Source:** Hugging Face dataset `ArnobBot/Medicine-Dataset-of-Bangladesh`
  (a compilation of medicine listings from public sources).
- **Licence label:** MIT, as labelled by the dataset's uploader. The upstream rights of the
  listed product names and data were **not independently verified**.
- **Snapshot date:** 2026-12-23 (dataset version `bd-allopathic-v1`).
- **Trimming:** kept only `type == allopathic` rows with a brand name and a generic name, and
  removed exact duplicate rows. Kept five columns: `brand_name`, `generic_name`, `strength`,
  `dosage_form`, `manufacturer`. Prices, package text, slugs, herbal products and source IDs are
  not included.
- **Encoding:** UTF-8. Undecodable bytes in the source were replaced when trimming.
- **Rows:** 21,301.

## Caveats

- This list is a **search aid for suggestions only**. It is not a verified drug formulary.
  A match never corrects what was read from a prescription, and the user must confirm every
  medicine.
- Names, strengths and manufacturers may be outdated or wrong. Do not use this list to decide
  doses or product identity.

## Loading

`python -m app.medications.seed` loads the file idempotently. Rows get deterministic UUIDv5 ids.
A dataset version that is already loaded is skipped.
