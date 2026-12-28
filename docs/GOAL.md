# The goal: make FamilyMed ready for real families

Written 2026-12-28 from the owner's words. This replaces "ship what we have to closed testing". The owner wants a product that stands out, not another round of small fixes, and does not want to return to it because something basic was left weak. Claude Opus makes the product, design and technical decisions and carries them through.

## What the owner asked for
1. **Prescriptions are read right**, including handwriting and Bangla: better models of our own or open ones, retrieval over medicine databases, so the app knows which medicine is which.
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
- Prescription photos are not sent to any AI company.
- Family links need the other person's consent, and either side can end them.
- Listing, privacy page and data safety form must match what the app does.
- No secrets or real prescriptions in Git: this repository is public.
- The owner wants plain short messages, few questions, and to see progress on the phone.

## Done means
- **Reading:** measured on a varied set of printed and handwritten, English and Bangla prescriptions with known answers. Report name, strength, dose and duration accuracy, and the count of wrong values shown as certain, which must be zero on the set.
- **Family:** two real phones linked; a change on one reaches the other; a missed dose alerts the right person once.
- **Reminders:** proven on a real phone when closed, offline, after a restart, and over a day.
- **Design:** the owner has seen and approved the new direction before the large rebuild, and every main screen is checked on a real phone in both languages.
- **Release:** free hosting whose sleep the user does not notice and whose data is backed up, crash reports, signed bundle, and Play forms that match.
- Say plainly what was not verified.

## Owner's decision, 2026-12-28: no money, no AI company keys
FamilyMed must run without paid services and without an API key from any AI company until it earns money.

- **Reading runs on our own server, not on the phone** (owner, 2026-12-28). People install a small app from the Play Store and nothing depends on how strong their phone is. The phone's built-in printed-text reader and typing stay as the way out when the server cannot be reached. Do not switch on the Anthropic path from PR #20. Keep what is useful there: unclear values become questions, and step-down doses.
- **This PC is the server for now**, prepared so that everything can move to a rented one: `infra/server/`. It has no public address; only the owner's own devices reach it through Tailscale. Opening it to the internet, or putting real users on it, needs the owner's yes.
- **Order of work for the reader:** (1) test ready-made open models; (2) improve matching with the medicine list; (3) make a small model of our own, taught by a larger open one (distillation), as below.
- **Our own small model** (owner's idea). Teacher: an open model whose licence allows it, such as Qwen3-VL (Apache 2.0). Do not teach from the answers of a closed AI service without checking its terms, as they often forbid it. Student: a small reader for single lines or medicine names, followed by the medicine list. The teacher's mistakes are copied, so mix in the human-labelled public sets and made-up handwriting, and keep a test set that neither model has seen. It is worth shipping only if it beats the ready-made model or is much faster at the same accuracy.
- **Shape to test first:** find each medicine line, read the name, then match it with the medicine list together with strength and form. When unsure, show the top three to choose from. Compare with small open vision models that run on a server without a graphics card.
- **Candidate data, all listed by Mendeley as CC BY (credit required; read each page's full terms):** Doctor's Handwritten Prescription BD (Mendeley zjjtptvn6f: 78 names, 4,680 word images), RxHandBD (Mendeley dsb5r6vskg: 5,578 words), Image-to-Text Bilingual Medical Prescriptions (Mendeley tg2hm7n2bs: 600 full images). Add made-up handwriting for names they do not cover. Models to check: MiniCPM-V 4.6 (1.3B), PaddleOCR-VL-1.6, LFM2-VL-450M, BornoDrishti. Bangla handwriting is not proven for any of them.
- **Be honest about accuracy.** Test on prescriptions the model never saw. If reading is not good enough, picking and typing names must be so fast that the app is still good without it.
- **The old free server** (Render and Neon) stays live and unchanged until the new one is proven. It is too small for a reading model. Design for a sleeping server: reminders live on the phone, and the app opens from saved data.
- **Google sign-in and Firebase** in the free plan, in a separate FamilyMed project, set up as in the owner's app Deener Alo. Messaging is listed as free; check current limits.
- **Two devices for testing:** the Motorola and one emulator, started with little memory because one crashed the desktop app before.

## First results with ready-made models (2026-12-28)
One real handwritten prescription and one printed sample, on the PC's processor limited to 4 threads, no graphics card, through `own_reader.py`. **One paper is not a measurement.** Details are private: `../private-test/READING-RESULTS.md`. Never put what a real prescription says into this public repository.

| | MiniCPM-V 4.6 (Q4) | Qwen3-VL-2B-Instruct (Q4) |
|---|---|---|
| Printed sample | All right, 9 s | All right, 51 s |
| Handwritten: medicines found | All, rough spelling | All, better spelling |
| Handwritten: doses | Wrong | Partly right; durations wrong |
| Other lines listed as medicines | Yes | Yes, lab tests |
| Time for the handwritten one | 18 s | 56 s |
| Memory | 2.3 GB | 3.7 GB |

The medicine list then corrected most of the rough spellings. Qwen is running now because it reads better. A rented processor will be slower, so expect to need a queue with a "ready" message, or a smaller model.

Next for reading: drop lines that are diagnoses or tests; strip "Tab." and strength from names; use form and strength to order the choices; ask for one thing at a time (names, then doses); crop lines; build the real test set; then decide on distillation.

## The server on this PC (running since 2026-12-28)
`infra/server/README.md` explains it. All nine checks of `infra/check_server.py` pass and a backup was saved. It is set to start by itself after a restart (not tested). Not done yet:
- The private HTTPS address for the phone (one command by the owner, with a password).
- An app build that uses this address. **First** correct the consent text (`rxConsentBody`, English and Bangla) and the privacy pages, which still say that photos go to Anthropic.
- Restoring a backup into an empty server has been written but not tried.

## How to work on this (owner, 2026-12-28)
This is the one big build; afterwards there should be only maintenance and small fixes. Take the time to observe, compare, plan and review before building. Do not trade a good decision for a quick one. **Use what already exists before making anything:** adopt a proven model, package or dataset if its licence and test results allow, adapt it if it nearly fits, and train or build only what is missing. Write down what was compared and why it was chosen.

## Design standard: a professional company's product
The owner does not want it to look like a small startup's app or careless work. Vision, technology and design must read as one product.

What is weak today, seen on the phone on 2026-12-28:
- Home is mostly empty, and a due medicine cannot be marked taken there.
- There is no navigation. Everything hangs from one screen and a sheet behind the account picture.
- The medicine sheet mixes today's answer, editing times, pausing and stopping in one place.
- A medicine page says nothing about the medicine.
- The week strip shows empty boxes with no meaning for a new user.

What the new design must do:
- Start from the jobs, not the screens: take what is due now, know that the family is fine, add a prescription, understand a medicine, prepare for the doctor or the pharmacy.
- Two clear experiences: the person taking medicine (one large action, Bangla, voice) and the person who cares for them (overview, alerts, history).
- One design system with written rules for type, spacing, colour, icons, motion and states, used everywhere. Every screen has designed empty, loading, offline, error and large-text states.
- Study leading health and finance apps for structure and restraint, without copying them.
- Compare at least two different directions as working prototypes, review them critically, then show the owner the best one with the reasons.
- Readable for older people: large text, strong contrast, large touch areas, and colour is never the only signal.

## Needs the owner (ask for these together, early)
- A few clicks to create the Google/Firebase project for FamilyMed, step by step when it is needed.
- More prescriptions with names covered, from different doctors, and the right answers for them.
- A yes before merging into `main`, which deploys the server.
