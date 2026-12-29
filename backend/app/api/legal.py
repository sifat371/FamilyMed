"""Public privacy and account-deletion information for the Android listing."""

from html import escape
from urllib.parse import quote

from fastapi import APIRouter
from fastapi.responses import HTMLResponse

from app.config import get_settings

router = APIRouter(tags=["legal"])


def _page(title: str, body: str) -> HTMLResponse:
    return HTMLResponse(
        "<!doctype html><html lang='en'><head>"
        "<meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'>"
        f"<title>{escape(title)} — FamilyMed</title>"
        "<style>body{font:16px/1.6 system-ui,sans-serif;max-width:760px;"
        "margin:32px auto;padding:0 20px;color:#202b2a}"
        "h1,h2{line-height:1.2}a{color:#155a50}</style>"
        "</head><body><nav><a href='/privacy'>Privacy</a> · "
        "<a href='/account-deletion'>Account deletion</a></nav>"
        f"<main>{body}</main></body></html>",
        headers={"Cache-Control": "public, max-age=3600"},
    )


@router.get("/privacy", response_class=HTMLResponse, include_in_schema=False)
async def privacy() -> HTMLResponse:
    email = escape(str(get_settings().support_email or "support email not yet configured"))
    after_reading = (
        "text is recognised on your phone, and the recognised text is sent to FamilyMed's "
        "server together with the photo, which is stored as described above. "
    )
    if get_settings().reader_url:
        reading = (
            "For each photo the app asks whether AI may read it. This is optional. If you "
            "agree for that photo, an AI model that runs on FamilyMed's own server reads it. "
            "The photo is not sent to any AI company and is not used to train AI. If you do "
            "not agree, " + after_reading
        )
    else:
        reading = (
            "No AI reads your photo: " + after_reading + "The photo is not sent to any AI "
            "company and is not used to train AI. "
        )
    reading += "Readings are suggestions: you confirm every medicine before it is saved."
    body = (
        "<h1>FamilyMed Privacy Policy</h1>"
        "<p>Effective: December 2026</p>"
        "<p>FamilyMed helps caregivers organize family medication records, routines, "
        "and reminders. It does not provide a diagnosis or prescription.</p>"
        "<h2>Information handled</h2>"
        "<p>Account names, email addresses, password hashes where applicable, "
        "Google account IDs when used, preferred languages and "
        "timezones; family-member names, relationships, optional dates of birth; "
        "medicine names, strengths, routines, how many are left if you count them, "
        "reminders and dose history. "
        "The app keeps account-scoped local copies to support normal operation.</p>"
        "<h2>Prescription photos</h2>"
        "<p>If you choose to photograph a prescription, FamilyMed stores that photo on its "
        "servers, along with the medicine lines read from it and any doctor or facility name "
        "that was read. The photo is re-saved as a JPEG with location and camera metadata "
        "removed. Manual entry of medicines is always available without a photo.</p>"
        "<h2>How prescriptions are read</h2>"
        f"<p>{reading}</p>"
        "<h2>Problem reports</h2>"
        "<p>When the app fails, it sends FamilyMed the kind of error, the place in the program "
        "and the app version. This holds no name, account, medicine or error text, and is "
        "deleted 90 days after the failure was last seen.</p>"
        "<h2>Purposes</h2>"
        "<p>We use this information to register accounts, authenticate users, "
        "save medication-care data, display reminders and history, and help you enter "
        "medicines from prescriptions that you choose to photograph.</p>"
        "<h2>Hosting and sharing</h2>"
        "<p>Account and care records are processed on FamilyMed's API and PostgreSQL "
        "database, with infrastructure supplied by the hosting provider. "
        "We do not sell medication-care records or use them for targeted advertising. "
        "Information may be processed by infrastructure providers needed to run "
        "the service, or disclosed where legally required.</p>"
        "<h2>Family members you share with</h2>"
        "<p>Nobody else sees your records unless you share them. You share by giving another "
        "person a code. Before they join, the app shows what will be shared. People who look "
        "after the family can see everyone in it: medicines, routines, prescriptions and dose "
        "history, including who marked a dose and when. A person who joins with their own phone "
        "sees only their own records, and the family sees what they mark. If a dose is not "
        "marked, one chosen person is told. The family's owner can remove a person, and anyone "
        "can leave at any time. After that they no longer have access through the app. Records "
        "already written stay with the family.</p>"
        "<h2>Security</h2>"
        "<p>Production mobile-to-server traffic uses HTTPS, passwords are hashed, "
        "and access to care records requires account authentication. "
        "No internet service can guarantee absolute security.</p>"
        "<h2>Notifications</h2>"
        "<p>Android notification and alarm permissions support scheduled reminders. "
        "You can change notification permissions in your device settings.</p>"
        "<h2>Retention and deletion</h2>"
        "<p>Care records and prescription photos remain while the account is active. "
        "Deleting a prescription removes its photo and its extracted readings; confirmed "
        "medicines stay in your medication list. "
        "Authenticated account deletion removes the account and associated "
        "single-owner family-care records, including prescription photos and readings, "
        "from the live database and file storage. If you share a family that you own, first hand "
        "it over or remove the other people. If you only joined one, your access ends and the "
        "family keeps its records; "
        "operational logs and database backups may persist for their respective "
        "retention periods. "
        "See <a href='/account-deletion'>account deletion instructions</a> "
        "for a request pathway even without the app.</p>"
        "<h2>Children</h2>"
        "<p>FamilyMed is intended for caregivers, not use by children. "
        "A caregiver may optionally organize care records for dependents.</p>"
        "<h2>Contact</h2>"
        f"<p>Privacy and data requests: <a href='mailto:{email}'>{email}</a>.</p>"
    )
    return _page("Privacy Policy", body)


@router.get("/account-deletion", response_class=HTMLResponse, include_in_schema=False)
async def account_deletion() -> HTMLResponse:
    support = str(get_settings().support_email or "support email not yet configured")
    email = escape(support)
    mailto = escape(
        f"mailto:{support}?subject={quote('FamilyMed account deletion request')}",
        quote=True,
    )
    return _page(
        "Account deletion",
        "<h1>Request deletion of your FamilyMed account</h1>"
        "<p>If FamilyMed is installed and you can sign in: open "
        "<strong>your picture → Privacy and about → Delete account</strong>, "
        "confirm with your password or Google account, "
        "and confirm permanent deletion. This also removes the "
        "single-owner family medication-care records from the live database.</p>"
        "<p>If you cannot access the app or already uninstalled it, "
        "you can request deletion without reinstalling: "
        f"<a href='{mailto}'>email {email}</a> from the account's email address. "
        "Mention your FamilyMed account email so support can verify account ownership. "
        "<strong>Never send your password, medication details, or health records by email.</strong>"
        "</p><p>If other people share a family that you own, first hand it over or remove them "
        "on the Family page. Backup and log retention may require individual review. "
        "Support will explain any necessary retention before processing the request.</p>",
    )
