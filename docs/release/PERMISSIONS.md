# Permissions and exact-alarm justification

## Declared permissions
| Permission | Why | Required? |
|---|---|---|
| `INTERNET` | Talk to the FamilyMed server | Yes |
| `POST_NOTIFICATIONS` | Show medicine reminders (Android 13+) | Yes for reminders |
| `RECEIVE_BOOT_COMPLETED` | Let the notification plugin restore scheduled reminders after a restart | Yes for reminders |
| `SCHEDULE_EXACT_ALARM` | Deliver reminders at the chosen minute | Optional; see below |

## Why SCHEDULE_EXACT_ALARM and not USE_EXACT_ALARM

**Finding (checked against Play policy text, 2026-12-23).** Google Play's "Exact Alarm Permission" policy, in Permissions and APIs that Access Sensitive Information, allows `USE_EXACT_ALARM` only for dedicated **alarm or timer apps** and **calendar apps that show event notifications**. Its full-policy wording is "The app is an alarm or timer app" and "The app is a calendar app that shows event notifications". For any other use case it says to evaluate whether `SCHEDULE_EXACT_ALARM` is an option. Medication reminder apps are not in the allowed list, so FamilyMed does **not** qualify for `USE_EXACT_ALARM`.

- The policy also says not to use the permission for non-critical features that do not directly contribute to the app's main purpose.
- The Android developer docs state that `USE_EXACT_ALARM` is granted on install, and that apps may not publish with it unless they qualify under the policy.

**Decision.** Keep `SCHEDULE_EXACT_ALARM`. The app asks for it, says on the home screen when it is off, and links to the system page.
- On Android 14 and later it is denied by default for most new installs, so the user must grant it.
- If the user refuses, the app uses inexact alarms (Android may hold them back for up to an hour), keeps reminders working, and reports the state honestly.

**Open risk.** The policy says "alarm app", not "reminder app". A reviewer could argue a medication reminder is closer to an alarm, but the policy's listed use cases do not include it. Treat Play approval of `SCHEDULE_EXACT_ALARM` as the outcome to check, not something guaranteed.

## Play Console declaration
Declare `SCHEDULE_EXACT_ALARM` under the exact alarm permission declaration. Use this description:
> FamilyMed sends medicine reminders at the time a caregiver sets (for example, 8:00 AM for a morning dose). Exact timing matters because a dose may be due at a specific time. The user can grant or revoke this permission at any time. If it is not granted, reminders still work but may be late, and the app shows that state.

Check the current declaration form wording in Play Console before submitting.

## Sources (checked 2026-12-23)
- Play policy, Exact Alarm Permission (allowed uses of USE_EXACT_ALARM): https://support.google.com/googleplay/android-developer/answer/16558241
- Exact alarms on Android 14 and later (SCHEDULE_EXACT_ALARM default denial, USE_EXACT_ALARM for calendar and alarm clock apps): https://developer.android.com/about/versions/14/changes/schedule-exact-alarms
- Exact alarms on Android 14 and later: https://developer.android.com/about/versions/14/changes/schedule-exact-alarms
- Target API level requirement: https://developer.android.com/google/play/requirements/target-sdk
- Play target API policy page: https://support.google.com/googleplay/android-developer/answer/11926878

## Added by libraries (seen in the 1.0.0+3 release build, unchanged from 1.0.0+2)
`VIBRATE`, `WAKE_LOCK`, `ACCESS_NETWORK_STATE`, `FOREGROUND_SERVICE` and `FOREGROUND_SERVICE_SHORT_SERVICE` (background check for family alerts), and `USE_BIOMETRIC` / `USE_FINGERPRINT` (secure sign-in storage). If Play Console asks about a foreground service, check the current form before answering.
