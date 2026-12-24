#!/usr/bin/env python3
"""Checks a deployed FamilyMed server with a made-up account, then deletes that account.

    python3 infra/check_server.py https://<host>
"""

import json
import secrets
import sys
import time
import urllib.error
import urllib.request

BASE = sys.argv[1].rstrip("/") if len(sys.argv) == 2 else sys.exit(__doc__)
API = BASE + "/api/v1"


def call(method, url, body=None, token=None):
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    data = None if body is None else json.dumps(body).encode()
    request = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=120) as response:
            status, raw = response.status, response.read()
    except urllib.error.HTTPError as error:
        status, raw = error.code, error.read()
    try:
        return status, json.loads(raw)
    except ValueError:
        return status, raw.decode(errors="replace")


def check(name, passed, detail=""):
    print(("ok    " if passed else "FAIL  ") + name, detail)
    if not passed:
        check.failed = True


check.failed = False
start = time.monotonic()
status, body = call("GET", API + "/ready")
check("server and database ready", status == 200, f"{time.monotonic() - start:.1f}s")
if check.failed:
    sys.exit(f"The server answered {status}.")
for path in ("/privacy", "/account-deletion"):
    status, page = call("GET", BASE + path)
    check(path, status == 200 and "not yet configured" not in str(page))
check("developer pages are off", call("GET", BASE + "/openapi.json")[0] == 404)

email = f"check-{secrets.token_hex(8)}@example.com"
password = secrets.token_urlsafe(16)
account = {"name": "Server check", "email": email, "password": password}
status, body = call("POST", API + "/auth/register", {**account, "preferred_language": "bn"})
check("sign up in Bangla", status == 201 and body["user"]["preferred_language"] == "bn")
if check.failed:
    sys.exit(1)
token = body["access_token"]
try:
    status, body = call("GET", API + "/medicines/search?q=napa", token=token)
    check("medicine list loaded", status == 200 and len(body) > 0)
    status, body = call("GET", API + "/auth/me")
    check("records need signing in", status == 401)
finally:
    status, _ = call("POST", API + "/auth/me/delete", {"password": password}, token)
    check("the made-up account is deleted", status == 204)
status, _ = call("POST", API + "/auth/login", {"email": email, "password": password})
check("and cannot sign in again", status == 401)
sys.exit(1 if check.failed else 0)
