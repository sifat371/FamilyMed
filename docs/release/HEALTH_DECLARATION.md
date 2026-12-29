# Play Console health apps declaration (draft)

Google requires a health apps declaration for apps in health categories. Answer from what the app really does.

## Summary answers
- **Does the app provide health services or features?** Yes: medicine reminders, dose records, and family-care history.
- **Is it a medical device or does it diagnose, treat, cure, or prevent disease?** No. FamilyMed does not diagnose, treat or prevent disease, and does not recommend doses. It is a record and reminder tool, and the app says so on its Privacy and about page and in the listing.
- **Does it provide medical advice?** No.
- **Does it use health data?** Yes: medicine names, strengths, schedules, how many are left and dose status entered by the user.
- **Is health data shared with third parties?** No. Prescription photos are read by a model on FamilyMed's own server and are not sent to any AI company (see DATA_SAFETY.md). The user can share records with family members by a code, and can send the page for the doctor with an app of their own choice. FamilyMed itself sends it to nobody.
- **Is the app for children?** Not designed for children. Adult caregivers record family members' medicines. Confirm this with the owner before answering the target-audience questions.

## Notes for the reviewer
- Test account: use only fictional records. Describe the "Reminders not ringing?" page and the test reminder button.
- Medication suggestions come from a medicine list. Suggestions are never activated without user confirmation.

## Exact alarm permission
The app declares `SCHEDULE_EXACT_ALARM` only, not `USE_EXACT_ALARM`. Play's exact-alarm policy (https://support.google.com/googleplay/android-developer/answer/16558241) allows `USE_EXACT_ALARM` only for alarm, timer and calendar apps. See PERMISSIONS.md.

Verify the current Console wording and any new questions before submitting.
