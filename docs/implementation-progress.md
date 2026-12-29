# FamilyMed V1 — Implementation checkpoint

Updated 2026-10-09. Canonical handoff; fetch and verify remote before resuming.

## Branch and preservation
- Active: `feat/v1-care-reminder-reliability`, based on PR #11 HEAD `bd41801a4877b3241b88a589965daea8a8bd926e`.
- Verified open/unmerged stack: [#9](https://github.com/sifat371/FamilyMed/pull/9) → [#10](https://github.com/sifat371/FamilyMed/pull/10) (`504bfd0`) → [#11](https://github.com/sifat371/FamilyMed/pull/11) (`bd41801a`). PR #11 backend/mobile CI both SUCCESS.
- Current draft [PR #12](https://github.com/sifat371/FamilyMed/pull/12) targets `feat/idempotent-medication-creation`; no merge or deployment authorized.
- Verified implementation pushes: `e199e19` (session-safe reminders/retries), `c0deebf` (fresh-cache history correction).
- Preserve original local changes: `backend/uv.lock`, `mobile/pubspec.lock`, `docker-compose.yml`, generated `mobile/android/build/`, and ignored `.env`. Excluded from commits.

## Completed inherited work (do not repeat)
- Manual medicine save opens routine setup using persisted ID; back returns to profile without creating another medication.
- PR #11 adds retry-safe creation UUID, atomic backend insert, mismatch/account/member isolation and legacy compatibility; no migration required.
- New routines use member timezone and medication dates; existing routines preserve their timezone/date boundaries. Failed schedule lookup blocks saving and offers retry.
- Four functioning Today/Family/History/Me tabs; global history, correction refresh, persisted account name/language, logout and family care settings.
- Family create/edit supports explicit IANA timezone selection, with explanation that existing routines retain their saved timezone.
- Figma theme and local navigation assets; routine/reminder layouts tested in English/Bangla at 360×800, 390×844, 480×960 with 1.5× text.

## Current development slices
- `e199e19`: coordinator persists across account changes and reads current repository on refresh. Clear invalidates stale responses and serializes cancellation after platform scheduling. App rechecks account after sync; account changes clear reminders.
- Preference read and scheduling errors offer Retry. Scheduling retry does not rewrite the enabled preference; disable reconciliation failures remain visible.
- History correction now carries the server history dose into the form and seeds an absent cache row before queuing correction. Historical doses need not have appeared in Today.
- History seeding never overwrites an existing queued action and does not make historical doses eligible for reminders.
- Added regression tests for late feed responses, scheduling/clear overlap, new-session refresh, retry behavior, empty-cache history correction and preservation of queued snapshots.

## Latest slice: History routes and compact navigation
- Verified PR #12 CI at `d7c1c0d`: backend and mobile both SUCCESS (run `37843238587`).
- Added production-router regression coverage for global/member History → correction → save/cancel → originating History, refreshed status and selected History tab.
- Fixed an uncaught refresh exception after successful correction when global History reload fails. Provider error/Retry UI remains responsible for recovery; retry does not resubmit the correction.
- Compact 360×640 English/Bangla tests at 1.5× text cover all four tabs, correction scrolling, reachable save button and return navigation. No additional compact layout changes were needed.
- Current validation: `flutter analyze --no-pub` PASS; targeted History/navigation/account suites: 12 passed (7 new route/compact regressions).
- Tests use the production router and correction/sync repositories with in-memory storage and a controlled server fixture; they do not replace live API/device verification.

## Prior milestone verification
- `flutter analyze --no-pub`: PASS.
- Full `flutter test --no-pub --reporter expanded`: 98 passed, 1 opt-in live test skipped by default.
- Opt-in live test against loopback HTTP API + isolated Postgres: PASS, including newly added correction after relogin with an empty Drift cache and server history verification.
- Live scenario also covers two medicines/three doses, declined reminders, snooze/taken/skip/correction, preferences, lifecycle and cross-account isolation. Notification scheduler is substituted; this is not device UI QA.
- Backend `uv run --frozen pytest -q`: 75 passed. `uv run --frozen ruff check .`: PASS.
- Isolated test database: existing container `familymed-product-test-20261008`, loopback 55438; no changes to `.env` or actual user data. Live API started on loopback 58008 for tests.
- `flutter build apk --debug --no-pub`: PASS; `mobile/build/app/outputs/flutter-apk/app-debug.apk`.
- `flutter devices` / `flutter emulators`: Linux/Chrome only; no Android device or AVD. Device notification delivery, boot restoration and full UI walkthrough unverified.

## Remaining V1 acceptance
- [ ] A: Manual-care and retry protection implemented; complete device UI walkthrough remains.
- [ ] B: Working Figma-derived navigation/screens; full rendered comparison remains. Account deletion needs a scoped implementation/retention plan before release.
- [ ] C: Automated checks and live repository integration pass; Android notification permission/background/boot tests remain device-dependent.
- D optional: Prescription capture/OCR deferred; no fake extraction.
- Next: device/Figma render QA when available; remaining device-dependent acceptance is listed above. History return/refresh and compact navigation task is complete.
- Use the live runner instructions in `docs/DEVELOPMENT_RUNBOOK.md`; do not point it at a database containing actual family records.

## 2026-12-23: closed-testing build (branch `feat/v1-closed-testing`, PR #17)
Plan and API contract: `docs/CLOSED_TESTING_PLAN.md`. Owner steps: `docs/release/OWNER_CHECKLIST.md`.

- Added prescription photo -> on-device text reading -> medicine suggestions -> human confirmation -> routine, optional consent-gated Claude reading, prescription history/deletion, reminder check, app icon, Play documents. This replaces "Prescription capture/OCR deferred" above.
- Checks: backend 286 passed and Ruff clean; mobile analyze clean, 315 passed, 1 opt-in live test skipped.
- Emulator (Android 16), debug build: sign-up, printed-prescription scan, review, routines, reminder with the app closed, tap opens the dose, offline "Taken" syncs later, snooze.
- Emulator, shrunken release build: sign-in, scan, 97 reminders scheduled, test reminder shown, reminders kept after a restart, Bangla screens, duplicate warning, prescription and account deletion (no user, family, medicine, dose or photo rows left, no pending alarms). This used a throwaway copy allowed to use the local http API; everything else was the same code.
- Release-only bugs found and fixed: ML Kit crashed at launch; the notification icon was stripped so no reminder could be scheduled. `mobile/test/release` guards the settings, but **always run a real release build before uploading**.
- The last fix (account errors shown next to the delete button) has a widget test and compiles in the release bundle; it was not re-run on the emulator.

Not verified: a real phone, camera capture, real or handwritten prescriptions, cloud reading (no key, never called), Google sign-in, the hosted server. The daily-only limit noted here earlier is gone, see the next section.

## 2026-12-24: dependable reminders, flexible routines, calmer screens
**Reminders and routines** (`d407847`): one reminder per person and minute, "Taken" and "Snooze" answer from the notification with the app closed, repeats after 10 and 20 minutes, daily / chosen weekdays / every N days. Migration `0006`.

**Screens** (compared with the Figma file, layout language kept):
- Today opens with what is due now and one button; taken doses fold into one quiet block; "Undo" after every answer.
- "Mark all as taken" is not offered when the same medicine is open more than once, so one tap cannot record several doses of it.
- Undo is a correction to `pending` (`POST /doses/{id}/correct`); both steps stay in the history.
- History shows seven days at a glance; a correction says what the record was before.
- Family shows today's progress; a medicine card has one main action, the rest is in its menu.
- Tabs replace each other and Android Back returns to Today (it used to retrace every tab).
- Bundled Inter and Hind Siliguri fonts (OFL), natural Bangla times and amounts, text contrast of at least 4.5:1.
- `flutter test tool/render_screens_test.dart` draws the main screens in both languages, normal and small phone with 150% text, into `mobile/build/screens/` in seconds.

**Checks:** backend 306 passed plus Ruff; mobile analyze clean, 351 passed. Release build on the Android 16 emulator: updated over the old version, all tabs in Bangla, "Mark all as taken" and Undo confirmed on the server.

Still not verified: everything in the list above, and the 12-hour reminder top-up over real time.

## 2026-12-25: one home screen and one-page setup (branch `feat/one-home-redesign`)
The owner asked for the app to be reimagined and approved a prototype. This replaces the four tabs and the older setup, review, routine and dose screens described above.

**Flow**
- Setup: photo (or a typed name), one page to check every line, "Start reminders". Only unclear lines ask a question. Pressing Start confirms every medicine on the page; nothing is confirmed or marked taken by itself.
- Home shows one thing at a time: what is due, a question about a late dose, or "Everyone is looked after". If the phone blocks reminders, or may ring them up to an hour late, home says so with a button.
- Person page: seven days, today's times, medicines. The medicine sheet holds answers, times, amount, days, pause and "Doctor stopped it".
- Account, language, reminder help and privacy sit behind the picture at the top. There are no backup or sync settings.

**Server:** sign-up accepts `preferred_language` (new accounts were always English before). A medicine without a routine can be ended. No migration.

**Checked**
- Mobile analyze clean, 243 passed, 1 opt-in live test skipped. Backend Ruff clean, 309 passed.
- 21 screens drawn in both languages, normal and 360 x 640 at 1.5x text (`flutter test tool/render_screens_test.dart`).
- Android 16 emulator, debug build, real local server: sign-up, printed sample photo, the name and weekday questions, start, both refusals of notifications and the way back from settings, on-time alarms, Bangla, a reminder at the exact minute, answering it, repeats cancelled.

A signed release build ran the Bangla sign-up, scan and start on the same emulator without errors.

**Not verified:** a real phone, camera capture, handwritten prescriptions, Google sign-in, the hosted server.

**Not built:** sharing a family or alerting relatives, a simple screen for the parent's own phone, refill reminders, a copy of my data. The first two need the hosted server.

**Known limit:** a dose shortly before midnight counts as missed at midnight.

## 2026-12-25: hosting prepared (nothing deployed)
Plan: Render Free and Neon Free, both without a card. Rehearsed with the production image at Render's limits (512 MB, 0.1 CPU) against a throwaway PostgreSQL 17 over TLS:
- First start on an empty database 40 s, wake-up 16 s (was 29 s; start-up is now one process, `app/serve.py`), 122 MB used.
- `infra/check_server.py` passed. `infra/backup.sh` saved a copy and restored it into a second database with equal row counts, and refused a database that was not empty.

Fixed on the way: a `%` in the database password stopped the start; sign-in had no limit on guesses (now 10 failures per email in 15 minutes); sessions ended after 30 days even in daily use, which also cleared the reminders (they now renew); sign-in errors were English for Bangla readers; API description pages are off in production.

Not verified: Render and Neon themselves, until the owner has accounts. New sign-ups are not rate limited.

## 2026-12-28: prescription reading works for handwriting (branch `fix/prescription-reading`)
**Why it failed:** the phone's reader knows printed Latin letters only, and the AI reading was offered only when the phone found nothing, was hidden when the server was asleep, and has never had a key on the server.

- The app asks for each photo and then reads with AI first. If AI fails or is at its limit, the phone's reader is tried by itself.
- The AI marks names and doses it is not certain of. Both become questions in the app; an unclear dose carries " (?)" and brings no duration. Handwritten ৪/8, ৭/9 and ১/2 are the main risk.
- A dose that steps down comes as neighbouring lines and becomes routines one after the other.
- `FAMILYMED_CLOUD_EXTRACTION_TOTAL_DAILY_LIMIT` (100) caps everyone together.
- Listing, data safety, health declaration and privacy page corrected; the listing no longer promises a shared family history.

**Checked:** see the pull request. **Not verified:** a live AI call (no key on the server yet), a real phone.

## 2026-12-28 (night): measured reading, shared families, one alert, two designs
Plan and milestones: `docs/PLAN.md`. This replaces the AI-company reading described above: photos are read only by FamilyMed's own server.

- **Reading** (`1f9d01c`): invented values are questions. Numbers and limits: `ai/reading/README.md`. Made-up pages only.
- **Families** (`ec0945c`, migration `0007`): owner, caregiver, viewer, and `self` for the person's own phone, which sees only their own records. A code lasts 48 hours, works once and shows what is shared before it is accepted. Either side can end it. One access rule in `families/access.py`. A shared family must be handed over, or the others removed, before its owner deletes their account.
- **Alert:** a worker inside the API saves one event for one person when a dose is not marked. The text must say "not marked", never "missed". Phones read `GET /care-events` and confirm with `POST /care-events/received`.
- **Bug found and fixed:** two phones answering the same dose at the same moment both succeeded. Now one succeeds and the other is told.
- **Backup:** the documented restore was carried out on empty throwaway servers, with made-up data and with this PC's own backup. Every table matched, and a restored account could sign in.
- **Test app beside the real one:** `--dart-define=FAMILYMED_PREVIEW=true` builds "FamilyMed test" with its own data.
- **PC server** updated to this code.

**Checked:** backend 361 passed and Ruff clean, including eight workers at once and two phones at once (both tests fail when the locks are removed). Mobile analyze clean, 262 passed. In the server package a real worker raised one alert, on time, and no second one. On the Motorola, a signed test build signed up and loaded Home in Bangla through the PC server's private address.

**Reading speed on this PC's processor:** 53 and 61 s for one page. The app waits 120 s, so a third person at the same moment would fail. Reading needs a queue and a "ready" message before real users.

**Not verified:** any of the family screens (they do not exist yet), two real phones, push, reading a photo on the phone through this server, reminders offline, after a restart and over a day on the real phone, real prescriptions beyond the owner's one.

**Next:** see the section below.

## 2026-12-28 (afternoon): the strip design, family screens and the simple screen
The owner handed the design choice to the developer. Chosen: A, the tablet strip, with the name and time of each mark. Rules: `docs/DESIGN_RULES.md`.

- **App** (`cc9049a`): tabs Today, Medicines, Family, Add. A day is a tablet strip. The person who takes the medicine gets one very large answer, "Read aloud" and "Not now". Families: invite, read the terms, agree, leave, remove, hand over, choose who is told and after how long. People who may only look are offered no changes. Photos wait in a queue on the server and Home says when one is ready.
- **One phone rings:** when a person joins with their own phone, the others' reminders for them go off. They come back to the owner when that phone leaves.
- **Privacy page and data-safety answers** now describe family sharing.

**Found by running it for real, and fixed**
- The photo reader kept an 8 GB cache inside a 5 GB limit, so it would have been stopped after some photos. The cache is off (`19be1fc`).
- Home said "Nothing more to do right now" while the family had already been told of an unmarked medicine.

**Checked**
- Backend 372 passed. Mobile analyze clean, 293 passed, 1 opt-in test skipped, in both languages and at 360 x 640 with 1.5x text. 116 screen pictures drawn; most of the new ones looked at.
- Emulator (Android 16, release build) as the carer with the PC server: invitation code, the other person joining, "joined" shown, three unmarked times gave three alerts, each shown once with the app closed. A dose marked elsewhere appeared with name and time.
- Emulator: app closed, flight mode, then a full restart. All 219 reminders were still planned, and the one for 13:10 rang at 13:10.
- Motorola (test app beside the real one) as the person's own phone: the simple screen, and a reminder on the minute with the app closed.

**Not verified:** two real phones together; offline and restart on a real phone; a whole day; the new screens in Bangla on a real phone; read-aloud by ear; how long an alert takes on a real phone that has been idle for hours (Android decides, 15 minutes at best). The emulator had to be told to trust its connection before it did background work, because the test network could not look up public addresses.

**Test data:** the Motorola's "FamilyMed test" app is signed in as a made-up person and rings for made-up medicines until it is removed or signed out.

## 2026-12-28: a page for the doctor
From a person's page: every medicine in use, how it is taken, since when it is in the app, what was marked in the last 30 days, and past medicines. It can be shown, or sent as text with any app the user picks. Nothing is sent by FamilyMed itself.
- Either the whole list loads or none of it. A list with one medicine silently missing would be worse than no list.
- It says "not marked", and that this does not mean "not taken". It gives no advice.
- Checked: 4 new tests, all app tests, pictures in both languages, normal and small with large text. **Not checked:** sending from a real phone, and no doctor has seen it.

## 2026-12-28: crash reports on our own server
Release builds send the kind of a failure, the places in the program and the app version to `POST /api/v1/problems`. No account, no name and no error text: an error's text can hold a medicine. The server refuses anything of another shape. Migration `0008`. Reports go 90 days after a failure was last seen. See them with `infra/server/fm problems`.
- Found on the way: a failed database statement wrote its values, which are health records, to the server's log. It no longer does (`hide_parameters`).
- Checked: backend 383 passed, mobile 302 passed. An emulator with a build that failed on purpose: the failure offline was kept, arrived one second after the next start, and the text "Amma Napa 500 mg" was not in it.
- **Not covered:** failures in Android's own code (Play Console shows those after release) and in background work while the app is closed.
- The privacy page, its draft and the data-safety answers say so.

## 2026-12-28: doses left, and "buy soon"
Somebody counts a medicine once, in its sheet. The app then shows about how many are left and the day they run out. From five days before, Home, the medicine lists and the sheet say "Buy soon". "Bought more" adds to it.
- **Never stored as a running number.** What is left is worked out each time from the last count and the doses since (`medications/stock.py`), so a late answer, an undo or a correction cannot leave it wrong. Migration `0009` holds only the count.
- **An unmarked dose counts as used.** It may have been taken, and hearing it a day early is harmless. The sheet says so. "Not taken" does not count.
- When more was marked taken than there was, or the unit changed, it asks for a new count instead of showing a number.
- People who may only look can see it, not change it.
- Checked: backend 391 passed, migration up, down and up again; mobile 308 passed; pictures in both languages, normal and small with large text.
- **Not covered:** no notification for "buy soon", only the screens. The simple screen does not show it. Counting needs a connection.

## 2026-12-30: closed-testing build 1.0.0+3 prepared (not merged, not deployed, not uploaded)
- Steps: `docs/release/CLOSED_TEST_UPLOAD.md`. The privacy page now offers AI reading only where the server has a reader.
- **Checked:** backend 393 passed, mobile 308 passed (1 opt-in skipped), analyze and Ruff clean. The production image upgraded a database at `main`'s schema within 512 MB and 0.1 CPU and passed `infra/check_server.py`. The signed build has the same key as 1.0.0+2, installed over it on the Motorola and opened on the welcome screen.
- **Not checked:** this build signed in against the deployed server, two real phones, the Play forms as they look today.
