# Owner checklist (steps only the owner can do)

Do these in order. Nothing here can be done by the app or the repository.

## 0. Merge
Merge PR #17, then PR #18. The server is built from `main`.

## 1. Neon (database, free, no card)
1. Sign up at https://neon.com and create a project: **Postgres 17**, region **Singapore**.
2. Under Connect, turn **connection pooling off** and copy the address.
3. Save it on the build machine only, never in chat or in the repository:
   `~/familymed-hosting/database.env` with one line, `FAMILYMED_DATABASE_URL=<address>`, then `chmod 600` that file.

## 2. Render (server, free, no card)
1. Sign up at https://dashboard.render.com with GitHub. Choose New > Blueprint and pick this repository.
2. Paste the database address, and enter the public support email. Leave the Anthropic key empty.
3. Check it, using the exact host Render shows: `python3 infra/check_server.py https://<host>`.
   It signs up a made-up account, tries the main parts and deletes the account again.
4. Save a first copy: `infra/backup.sh`. Run it daily once testers join.

What the free plans mean (checked 2026-12-25): the server sleeps after 15 quiet minutes and the next request waits up to about a minute; reminders still ring because they are set on the phone. Neon keeps 6 hours of history, so `infra/backup.sh` is the real backup. Move to a paid server before families rely on it.

## 3. Google sign-in (optional for closed testing)
1. In Google Cloud, create OAuth client IDs for Android and Web as described in `docs/GOOGLE_LOGIN_SETUP.md`.
2. Send only the **web** client ID to the build as `FAMILYMED_GOOGLE_WEB_CLIENT_ID`. If you skip this, Google buttons stay hidden. That is expected.

## 4. Build the release (on your machine)
1. The upload key already exists on the build machine in `~/familymed-signing/`. **Back up that folder in two private places.**
2. `mobile/android/key.properties` (git-ignored) is already set up there. On another machine, create it from the backup.
3. Build with the verified host, for example:
   `flutter build appbundle --release --dart-define=FAMILYMED_API_BASE_URL=https://<host>/api/v1 --dart-define=FAMILYMED_SUPPORT_EMAIL=<inbox>`
4. Install on a real phone and check: sign-up, a reminder at a real time, the Reminder check, and a test reminder.

## 5. Play Console
1. Create the app with package `com.familymed.familymed`.
2. Enable Play App Signing and upload the AAB.
3. Fill in the listing from `PLAY_STORE_LISTING.md`, using the graphics in `docs/release/assets/`.
4. Complete Data safety (`DATA_SAFETY.md`) and the health declaration (`HEALTH_DECLARATION.md`).
5. Declare `SCHEDULE_EXACT_ALARM` using `PERMISSIONS.md`.
6. Provide the public privacy policy URL and the in-app/web account deletion URL.
7. Create a closed testing track and add at least 12 testers. Keep them opted in for 14 days.
8. Send the invitation text from `CLOSED_TESTING_GUIDE.md`.

## 6. Decisions only you can make
- **Medicine data rights (decision required).** The medicine suggestions and the attribution in the app come from the HuggingFace dataset `ArnobBot/Medicine-Dataset-of-Bangladesh`. Its uploader labels it MIT. The upstream rights were **not independently verified**. Confirm the licence and whether the attribution wording (en and bn, on the Privacy and about page, `ctMedicineDataNote`) is acceptable before public release. If the rights are unclear, remove the suggestions list.
- The public privacy contact and retention period for the privacy policy.
- Whether AI cloud reading is enabled and whether an Anthropic key is configured.

## 7. Play photo disclosure (camera)
Play asks for a disclosure about photos and camera use only when an app declares the CAMERA permission. FamilyMed declares **no** CAMERA permission (verify the merged manifest in the release build). If a future build adds it, update the Data safety and photo disclosure answers first.
