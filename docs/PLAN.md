# The plan to a production-ready FamilyMed

Written 2026-12-28. It follows `GOAL.md`; the reasons behind it are in `PRODUCT_AND_ARCHITECTURE_STUDY.md`. Each milestone says how it is proven. Status here is changed only when that proof exists.

## The strong point
**A paper prescription becomes a routine the whole family can trust.** Three promises, which only work together:
1. **It asks instead of guessing.** Every value the reader is not sure of is a question beside the photo. Choosing or typing is fast enough that a bad reading costs seconds, not trust.
2. **The person and the family see the same day.** The parent answers on their own phone; one chosen person hears about it when a dose is not marked, once.
3. **Reminders that do not depend on us.** They live on the phone and ring without internet or our server.

**What we do not claim:** that we read every handwriting. Published tests on real handwritten prescriptions are poor even for the largest models (best 35% of medicines in Rosheta, arXiv 2612.11437, where pharmacists reached 94%). Scanning, family alerts, Bangla voice and stock count each exist in some rival. The combination and its reliability are the difference.

## First feature set
| In | Why |
|---|---|
| Take what is due now, from Home or the notification | The daily job; missing on Home today |
| Family: invite, the parent's own phone, one not-marked alert | The name's promise, and absent today |
| Prescription → questions → routine | The strong point |
| What this medicine is, from a named source | Asked for by the owner |
| Doses left, and "buy soon" | Cost and running out are common local reasons for missing medicine |
| Page for the doctor or the pharmacy | A job that needs only data we already hold |
| Simple mode: one large action, Bangla, spoken | For the person taking the medicine |

**Later:** hearts and voice notes, weekly story, Ramadan mode, handover between helpers, blood pressure and sugar notes.
**Never:** dosing advice, streaks that punish, advertisements, a limit on medicines, watching someone who has not agreed.

## User flow
Two experiences, chosen by who holds the phone and changeable in settings:
- **I take medicine:** open → what to take now → one large button → done. Everything else is one step away.
- **I care for someone:** open → is everyone fine? → the one thing that needs me → person → medicines and history.

Adding a medicine starts from one place: photo or typing → questions → times → confirm. Inviting: choose the person → is this their own phone, or someone who helps? → send a code → they see exactly what is shared → they accept.

## Architecture
Kept: Flutter, FastAPI, PostgreSQL, reminders on the phone, one server. Added:
- **One access rule** (`families/access.py`) used by every query, instead of five copies.
- **Care events**, saved in the same transaction as what caused them, so an alert cannot be lost or repeated.
- **A small worker inside the server process.** It creates coming doses, closes old ones and raises alerts. Row locks keep it correct if two servers run.
- **Delivery in two steps:** the phone asks for new events, in the background too; Firebase push makes that immediate once the project exists. Nothing depends on push.

| Choice | Compared with | Why |
|---|---|---|
| Worker inside the API | Separate container, Celery, cron | No extra service or memory; a table and row locks give exactly-once. Split it when load asks for it |
| Pull first, push added | Push only | Works before Firebase exists and on phones where push is blocked |
| Typed code of 8 characters, also usable in a link or QR | E-mail invitation, phone number search | No mail service, no way to look people up, works over any messenger |
| Server-side open model, then the medicine list | Phone-only reader; AI company | Owner's decision; handwriting fails on the phone reader |

## What each role can do
| Role | Sees | Changes |
|---|---|---|
| `owner` | Everyone in the family | Everything, invites, removes, hands over |
| `caregiver` | Everyone | Medicines, routines, doses |
| `viewer` | Everyone | Nothing |
| `self` (the person's own phone) | Only their own records | Their own medicines and doses |

Joining always needs both sides: the owner makes the code and the other person accepts after seeing what is shared. Both can end it at any time.

## Milestones
| # | Milestone | Proven by | Status |
|---|---|---|---|
| 1 | Reading never shows a wrong value as certain | `ai/reading`: 48 made-up pages with known answers, then real ones | Made-up pages done. **Real pages open** |
| 2 | Family on the server | Tests for every role, code, leaving and account deletion | **Done** 2026-12-28 |
| 3 | One alert for a dose that is not marked | Tests with a moved clock and two workers at once; then two phones | Server done, and an emulator showed each alert once with the app closed, 2026-12-28. **Two real phones open** |
| 4 | A backup can be restored | Restored into an empty database and compared table by table | **Done** 2026-12-28 |
| 5 | Design chosen | Two working prototypes in both languages | **Done** 2026-12-28: A. The owner handed the choice to the developer. Rules: `DESIGN_RULES.md` |
| 6 | New app: Home, person, medicine, add, family, simple mode | Widget tests in both languages and at large text; every screen seen on the Motorola | Built 2026-12-28; tests and pictures done. **Every screen on the Motorola: open** |
| 7 | Family on the phones | Motorola and a second device: a change arrives, an alert arrives once | Emulator with the PC server: done. The Motorola opened the simple screen and rang once. **Both together, both real: open** |
| 8 | Reminders hold | Motorola: closed, offline, restarted, 24 hours, with a log of due and shown times | Emulator: closed, offline and restarted together, rang on the minute. Motorola: closed, on the minute. **24 hours, and the rest on the Motorola: open** |
| 9 | Medicine details | Source, date and licence shown on the page; unmatched medicines say so | Needs a source |
| 9b | Doses left, and "buy soon" | Server tests for late, early, corrected and unmarked doses; app tests; pictures in both languages; then a real phone | Built 2026-12-28. **Real phone: open** |
| 10 | Better reading of real handwriting, and a queue: one page takes about a minute | Same measurement on pages no model has seen; five photos at once all finish | Needs data |
| 11 | Release | Signed bundle, crash reports, forms match, hosting that does not sleep | Crash reports done 2026-12-28. The rest needs the owner |

Order: 2, 3 and 4 need no design decision, so they come before 5. Milestones 8 to 10 run beside 6.

## Needs the owner
Prescription datasets and real prescriptions (1, 10), Firebase project (7, 11), a yes to merge and to open a server to the public (11).

## Design directions compared
| | A. The strip | B. The notebook |
|---|---|---|
| Idea | A foil tablet strip: a full pocket is still to take, an empty one is done | A household register: one line per dose, ticked and signed |
| Structure | By moment, then person | By person tabs, then time |
| Strong | Understood without reading or colour; one large action | Who marked what and when; suits many people |
| Weak | More than six times a day needs a second row; pills must not look like sweets | Mostly text; red reads as danger; small boxes |

**Chosen: A**, with the name and time beside every mark from B, and B's list by time inside Medicines. Large text pushed the medicines off the first version of A, so what to take now stands above the strip. No older person has tried either.

## Not decided
- **Records after leaving.** When a parent unlinks their phone, the family keeps the records it wrote. Whether the parent should be able to take or erase them needs thought, and legal advice before a public launch.
- **Medicine list.** The rights of today's list are unverified. "Medicinal Products in Bangladesh" (Mendeley zhtvkny53n, CC BY 4.0) is the candidate to replace it.
- **Medicine details.** openFDA label text (CC0) is the leading candidate; it is English and American, so it must be shown as such.
