# Permissions and exact-alarm justification

## Declared permissions
| Permission | Why | Required? |
|---|---|---|
| `INTERNET` | Talk to the FamilyMed server | Yes |
| `POST_NOTIFICATIONS` | Show medicine reminders (Android 13+) | Yes for reminders |
| `RECEIVE_BOOT_COMPLETED` | Let the notification plugin restore scheduled reminders after a restart | Yes for reminders |
| `SCHEDULE_EXACT_ALARM` | Deliver reminders at the chosen minute | Optional; see below |

## Why SCHEDULE_EXACT_ALARM and not USE_EXACT_ALARM
- Android 14 denies `SCHEDULE_EXACT_ALARM` by default for new installs of recent-target apps, so the user must grant it in system settings. The app asks for it, explains the state on the Me screen, and links to the system page.
- `USE_EXACT_ALARM` is granted at install, but Google restricts it to apps whose core function is an alarm, timer or calendar-style notification. A medicine reminder app does not clearly fall into those categories. Declaring it would invite rejection and would be harder to justify.
- If the user refuses exact alarms, the app uses inexact alarms (usually within a few minutes), keeps reminders working, and tells the user honestly on the Me screen.

## Play Console declaration
Declare `SCHEDULE_EXACT_ALARM` under the exact alarm permission declaration. Use this description:
> FamilyMed sends medicine reminders at the time a caregiver sets (for example, 8:00 AM for a morning dose). Exact timing matters because a dose may be due at a specific time. The user can grant or revoke this permission at any time. If it is not granted, reminders still work with a small delay, and the app shows that state.

Check the current declaration form wording in Play Console before submitting.

## Sources (checked 2026-12-23)
- Exact alarms on Android 14 and later: https://developer.android.com/about/versions/14/changes/schedule-exact-alarms
- Target API level requirement: https://developer.android.com/google/play/requirements/target-sdk
- Play target API policy page: https://support.google.com/googleplay/android-developer/answer/11926878
