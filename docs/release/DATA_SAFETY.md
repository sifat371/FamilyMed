# Play Data safety form: answers (draft)

Answers must match what the release build actually does. Re-check before each submission. Sources: the Play Console Data safety form and https://support.google.com/googleplay/android-developer/answer/10787469 (verify the current URL in Console help).

## Data collected (FamilyMed server)
| Data type | Collected | Shared | Optional | Purpose | Notes |
|---|---|---|---|---|---|
| Name | Yes | No | No (required to create an account) | Account management, family-member labels | Account and family members |
| Email address | Yes | No | No | Account sign-in, support | |
| Health info | Yes | No | No for medicines you enter; optional for scans | App functionality | Medicines, strengths, schedules, how many are left, dose status, dose times |
| Photos | Only if the user scans a prescription | No | Yes | App functionality | Prescription images. The scan feature **is** in this release, so declare **Photos**. |
| User IDs | Yes | No | No | Account management | Account ID, Google account subject ID if linked |
| App activity / other | Dose actions and timestamps | No | No | App functionality | Recorded as dose history |
| Crash logs | Yes | No | No | App functionality (repairing failures) | Kind of error, place in the program, app version. No account, no error text. Sent to our own server without signing in |

## Data not collected
Location, contacts, financial info, advertising IDs and device-wide browsing. No outside crash or analytics service is used.

## Security practices
- Data is encrypted in transit (HTTPS required for release builds).
- Users can request deletion of their account from inside the app and from the web.
- Data is not sold.

## AI reading on our own server
**Off in the closed test:** the public server has no reading model, so the app reads printed text on the phone and asks no AI question. The photo and the recognised text are still stored on the server. The rest of this section applies when the model is switched on.

After every photo the app asks whether AI may read it. If the user agrees, an open model on FamilyMed's own server reads the photo. **No AI company receives it**, so answer "no third-party sharing" for Photos and Health info. A hosting company that only runs our server is a service provider, which the form does not count as sharing. Check this again if the server moves.

## Sharing inside a family
A user can invite another person with a code, and that person then sees the family's records. The user starts this and the app shows what is shared before the other person agrees. Google's form does not count a transfer that the user starts and expects as "sharing", so the "Shared" column stays "No". Check the wording in Console help again when submitting. Dose history now also holds **who** marked a dose.

## Not sold, not used for ads
Answer "No" to "Is this data sold?" and "No" to targeted advertising.
