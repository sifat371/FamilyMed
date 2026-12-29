# FamilyMed design rules

The app is built around one picture: a **tablet strip**. A full pocket is still to take, an empty one is done. Everybody who has ever taken a tablet can read it, in any language. These rules keep every new screen part of the same thing. Pictures of all screens: `flutter test tool/render_screens_test.dart`, then `build/screens/`.

## Two people, two screens
| | The person who takes the medicine | The person who looks after them |
|---|---|---|
| Question the screen answers | What do I take now? | Is everyone fine, and what needs me? |
| Screen | `simple_home.dart`: no tabs, one very large answer at the bottom | `today_screen.dart` with the tabs Today, Medicines, Family, Add |
| Chosen by | Joining with a code for one's own phone | Everyone else. Either can switch under their picture |
| Words | "you", "I took it" | The person's name, "Taken" |

## Order on a screen
1. What needs an answer **now**, on green, at the top. Medicines stand above the strip, so large text never pushes them away.
2. The day as a strip.
3. The people, one line each.
4. What comes later.

One screen asks one question. A second question waits until the first is answered.

## Colour
| Name | For | Never for |
|---|---|---|
| `primary` green | Ground of the top, ordinary buttons | |
| `action` orange | The one action that matters now, and the ring around a pocket that waits | Two things on one screen; decoration |
| `warning` brown-red on `warningSoft` | A question or something that ends | "You did wrong" |
| Pill colours | Telling medicines apart, always the same one per name | Meaning |

**Colour never says something alone.** Taken is an empty pocket, a tick and a word. Waiting is a ring and a word. Text reaches at least 4.5 to 1 against its ground.

## Words
- Short, everyday, the same in Bangla and English. Bangla has its own sentence, never a word-for-word copy.
- **"Not marked", never "missed" or "not taken"** when nobody told us. We do not know, and a false alarm frightens a family.
- Say who and when: "Mitu, 8:05 AM".
- Never blame, count streaks or cheer. Never advise on a dose.
- Promise only what this phone can do. "This phone will ring" disappears while notifications are blocked.

## Size and touch
- Text follows the phone's setting. Everything must work at 360 x 640 with text at 1.5 times.
- Buttons are at least 48 high; the main answer on the simple screen is 76.
- Two answers of equal weight look equal ("Yes" and "No"). They stand on top of each other when the text is large.
- The action of a page with a long list stays at the bottom, in reach.
- Every pocket, code and icon has words for a screen reader. A code is read letter by letter.

## Every screen has these states
| State | Rule |
|---|---|
| Empty | Say what to do first, with the button for it |
| Loading | Show the frame of the page, no jumping |
| Offline | Show what the phone knows and say so. An answer is kept and sent later |
| Error | What to do next, and a retry. Never a code or an English server message |
| Only allowed to look | The change is not shown, rather than shown and refused |
| Slow (reading a photo) | Say how long, that one may leave, and where the result appears |

## Safety in the design
- Nothing becomes a routine and no dose is marked without a tap.
- Every answer can be undone at once and corrected later.
- What was not read with certainty is a question next to the photo.
- Before joining a family, the page lists who will see what. Leaving is always on the Family page.

## Parts
`GreenHead` and `OnGreen` (top), `FoilStrip` and `MiniStrip` (the day), `MedicineLine` (a medicine), `showFamilyMedSheet` (the only kind of sheet, above the tabs), `ButtonPair` (two answers), `PickChip` (choices), `actionButtonStyle`, `whiteButtonStyle`, `quietButtonStyle`. Use these before making a new one.

## Not tested
No older person and nobody outside the project has used it yet. The rules above come from the jobs, published guidance and the checks named here.
