# FamilyMed Privacy Policy — DRAFT (not yet approved or published)

**Release blocker:** Replace the contact details and confirm the actual hosting, backup, deletion and retention practices with the app owner BEFORE displaying this as a final privacy policy or entering a Play Store URL.

Last drafted: 2026-10-10. Updated: 2026-12-23 for the closed-testing release (see docs/release/).

FamilyMed is a medication-care organization and reminder app. It is not a medical diagnostic service, and reminder records are not a substitute for advice from a qualified healthcare professional.

## Information you provide
- Account name, email, and a securely hashed password when one is created; Google account subject ID when the user chooses Google sign-in or linking; account preferences such as language and timezone.
- Family-member names, relationships, optional date of birth, and care timezone.
- Medicines, strengths/forms, schedules, how many are left if you count them, dose status and the date/time of recording actions.
- Notification choices and app data necessary to display reminders and sync records.

## Prescription photos and AI reading (optional)
If you choose to scan a prescription, the photo is stored on our server with the scan record. An AI model on FamilyMed's own server reads it only after you agree for that photo; otherwise the text is read on your phone. The photo is not sent to any AI company.

## Problem reports
When the app fails, it sends us the kind of error, the place in the program and the app version. No name, account, medicine or error text is in it. A report is deleted 90 days after the failure was last seen.

## Why we use information
We process this information to authenticate accounts, organize medication-care records, display dose history, and schedule relevant reminders. We do not claim to diagnose illness, recommend doses, or independently prescribe medication. The app is not medical advice.

## Reminders and phone permissions
Notifications let reminders appear. Exact alarms let them arrive at the chosen minute; if you do not allow exact alarms, reminders still arrive but may be up to an hour late. The home screen says so when either one is off. Notifications hide medicine and family names on the lock screen.

## Medicine suggestions
Typing a medicine name can show suggestions from our medicine list. Suggestions are sent to our server as the text you typed. They are never saved as your medicine until you confirm them.

## Where the information is processed
FamilyMed's Android app stores account-scoped local caches, while its FastAPI server stores account and family-care data in PostgreSQL. The production server provider and region must be stated here once confirmed. A hosting vendor processes data to provide the service. Verify the actual subprocessors before publication.

## Family members you share with
Nobody else sees records unless the owner shares them with a code, and the app shows what is shared before the other person agrees. Caregivers and viewers see everyone in the family, including who marked a dose and when. A person with their own phone sees only their own records. One chosen person is told when a dose is not marked. The owner can remove a person and anyone can leave; records already written stay with the family. **To decide with legal advice:** whether a person who leaves can take or erase the records about them.

## Data access and disclosures
FamilyMed should only make family-care records available to authenticated authorized users. It does not intentionally sell medication records or use them for targeted advertising. Disclosures may be necessary to service providers operating FamilyMed or to comply with lawful requirements; the owner must verify all third-party services and any monitoring/logging before publishing.

## Security
Android-to-production-API communication must use HTTPS. Password hashes and access-control checks are implemented in the backend. No internet-connected service can be guaranteed perfectly secure. We do not claim independent security certification.

## Notifications
The Android app may ask permission to deliver medication notifications and schedule alarms. These permissions support medication reminders, and users may change permissions through Android settings.

## Account deletion
You can delete your account in the app under your picture, Privacy and about, or by using the web page at /account-deletion on our service.

## Retention and account deletion
**MUST CONFIRM BEFORE PUBLICATION:** State how long account and family-care records, server backups, operational logs, and local mobile caches remain. Provide both an accessible in-app account-deletion path and a publicly available web resource for users who have uninstalled the app. Respond to authenticated deletion requests and ensure associated data is deleted or disclose legally necessary retention.

## Children's data
**MUST CONFIRM BEFORE PUBLICATION:** State the intended age group and whether caregivers may enter dependent minors' care records, with appropriate safeguards. Do not designate the app for children without the corresponding compliance work.

## Changes and contact
The owner will update this policy if FamilyMed's functionality or processing practices materially change. Support/privacy inquiries: **[APP OWNER MUST CONFIRM PUBLIC SUPPORT EMAIL]**. The app shows the support address only when one is configured at build time.

**Do not deploy this draft as a completed policy.**
