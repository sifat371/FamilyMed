# Play Data safety form: answers (draft)

Answers must match what the release build actually does. Re-check before each submission. Sources: the Play Console Data safety form and https://support.google.com/googleplay/android-developer/answer/10787469 (verify the current URL in Console help).

## Data collected (FamilyMed server)
| Data type | Collected | Shared | Optional | Purpose | Notes |
|---|---|---|---|---|---|
| Name | Yes | No | No (required to create an account) | Account management, family-member labels | Account and family members |
| Email address | Yes | No | No | Account sign-in, support | |
| Health info | Yes | No (except see cloud reading below) | No for medicines you enter; optional for scans | App functionality | Medicines, strengths, schedules, dose status, dose times |
| Photos | Only if the user scans a prescription | Only with the consent described below | Yes | App functionality | Prescription images. The scan feature **is** in this release, so declare **Photos**. |
| User IDs | Yes | No | No | Account management | Account ID, Google account subject ID if linked |
| App activity / other | Dose actions and timestamps | No | No | App functionality | Recorded as dose history |

## Data not collected
Location, contacts, financial info, advertising IDs, device-wide browsing, and crash analytics (none is configured). If crash reporting is added later, update this form.

## Security practices
- Data is encrypted in transit (HTTPS required for release builds).
- Users can request deletion of their account from inside the app and from the web.
- Data is not sold.

## Cloud reading by an AI provider (on once the server has an AI key)
The app offers this first after every photo. A prescription photo may be read by Anthropic's Claude model in the cloud. This is **optional and happens only after the user gives consent for that specific scan**. The photo is then sent to Anthropic for reading. Disclose this under "Data shared with third parties" for Photos and Health info, with purpose "App functionality", and state that it is optional. If the owner does not configure an AI key, answer "no third-party sharing" for these types.

## Not sold, not used for ads
Answer "No" to "Is this data sold?" and "No" to targeted advertising.
