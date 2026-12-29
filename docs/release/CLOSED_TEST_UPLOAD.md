# Closed test upload: FamilyMed 1.0.0+3

Files are on the build machine in `releases/1.0.0+3/` (not in Git): the `.aab` to upload, an `.apk` of the same build, and screenshots in `screenshots/en` and `screenshots/bn`.

The build talks to `https://familymed-beta-api.onrender.com`. No AI reads photos there: the phone reads printed text, and anything else is typed.

## Order
1. **Merge PR #20 into `main` and let Render deploy it, before any tester installs.** The server on `main` today has no family sharing, alerts or counting, so this build does not work fully with it.
2. Check it: `python3 infra/check_server.py https://familymed-beta-api.onrender.com`, then `infra/backup.sh`.
3. Install the APK on a phone and try: sign up, a typed medicine, a reminder a few minutes ahead, a family code with a second phone.
4. Play Console: create the app, package `com.familymed.familymed` (permanent), free, category Medical or Health & Fitness.
5. Turn on Play App Signing and upload the `.aab` to a closed testing track.
6. Store listing: text from `PLAY_STORE_LISTING.md`, graphics from `assets/`, screenshots from the release folder.
7. App content: `DATA_SAFETY.md`, `HEALTH_DECLARATION.md`, exact alarm from `PERMISSIONS.md`, privacy policy `/privacy`, account deletion `/account-deletion` on the address above.
8. Add at least 12 testers, send the text in `CLOSED_TESTING_GUIDE.md`, and keep them opted in for 14 days.

## Known limits of this test
- The free server sleeps. The first screen can take about a minute, and a family alert can arrive late. Reminders are on the phone and do not wait for the server.
- Made-up names and medicines only.
- The rights of the medicine list are still unverified (`OWNER_CHECKLIST.md`, section 6). Decide before uploading.
- Google sign-in is off.
