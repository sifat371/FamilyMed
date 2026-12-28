# The goal: make FamilyMed ready for real families

Written 2026-12-28 from the owner's words. This replaces "ship what we have to closed testing". The owner wants a product that stands out, not another round of small fixes, and does not want to return to it because something basic was left weak. Claude Opus makes the product, design and technical decisions and carries them through.

## What the owner asked for
1. **Prescriptions are read right**, including handwriting and Bangla: better models, retrieval over medicine databases, so the app knows which medicine is which.
2. **Medicine details** shown in the app in a useful way.
3. **Connection with the parents' phone.**
4. **A richer notification system** and an easier way to use the app every day.
5. **More than one screen's worth of app:** real features, a better user flow, and a UI that is clearly better than today's. The owner is not satisfied with the current UI or flow.
6. **A strong point** against other apps with the same idea.
7. **Production ready.** Closed testing follows; it is not the goal itself.

## Read first
- `docs/PRODUCT_AND_ARCHITECTURE_STUDY.md` (untracked, keep it): rivals, 4,747 reviews, architecture gaps, proposed order. Check rivals again; it is a proposal, not a decision.
- The newest sections of `docs/implementation-progress.md`, then `AGENTS.md` and `codex.md`.

## Where things stand (verified 2026-12-28)
- PR #20 (`fix/prescription-reading`) contains #19. All checks pass. Not merged. Merging to `main` deploys the server, and needs the owner's yes.
- The server is live at `familymed-beta-api.onrender.com` on free hosting. It sleeps; the first answer took 38 s. It runs the older code from `main` and has **no AI key**.
- Tested on a real Motorola Edge 30 (Android 14) with the signed release build: sign-up, a printed sample read perfectly in 7 s, typed medicine with suggestions, a reminder on the exact minute with the app closed, "Taken" from the notification, repeats cancelled, reminder check, Bangla switch.
- The owner's handwritten prescription still fails on the phone, because AI reading is not on. **No AI call has ever been made by this server.** The new reading code is tested only with pretend answers.
- Known trap: handwritten ৪/8, ৭/9 and ১/2 look alike. An uncertain name or number must become a question, never a guess.
- Not built: family sharing, parent's phone, push messages, background worker, medicine details, stock count, crash reports. Google sign-in is built but has no client ID.
- The medicine list (21,301 rows: brand, generic, strength, form, maker) has no usage, side-effect or price details, and its source rights are unverified. Any new source needs a licence that allows this use.

## Rules that stay
- Nothing becomes active, and no dose is marked taken, without a person confirming. No dosing advice, no diagnosis. Medicine details come from a named source, never from a model's memory.
- A photo goes to an AI provider only after a yes for that photo.
- Family links need the other person's consent, and either side can end them.
- Listing, privacy page and data safety form must match what the app does.
- No secrets or real prescriptions in Git: this repository is public.
- The owner wants plain short messages, few questions, and to see progress on the phone.

## Done means
- **Reading:** measured on a varied set of printed and handwritten, English and Bangla prescriptions with known answers. Report name, strength, dose and duration accuracy, and the count of wrong values shown as certain, which must be zero on the set.
- **Family:** two real phones linked; a change on one reaches the other; a missed dose alerts the right person once.
- **Reminders:** proven on a real phone when closed, offline, after a restart, and over a day.
- **Design:** the owner has seen and approved the new direction before the large rebuild, and every main screen is checked on a real phone in both languages.
- **Release:** hosting that does not sleep or lose data, backups, crash reports, signed bundle, and Play forms that match.
- Say plainly what was not verified.

## Needs the owner (ask for these together, early)
- An Anthropic API key with a spending limit, set on the server by the owner and never sent in chat.
- Yes or no to paid hosting, and to merging into `main`.
- A Google OAuth client ID and a Firebase project for push messages.
- More sample prescriptions with names removed, and a second phone.
