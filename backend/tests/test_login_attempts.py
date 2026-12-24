import pytest

from app.auth.login_attempts import MAX_EMAILS, MAX_FAILURES, WINDOW_SECONDS, LoginAttempts
from app.auth.login_attempts import login_attempts as shared
from app.common.errors import ApiError

LOGIN = "/api/v1/auth/login"


async def test_guessing_stops_even_with_the_right_password_until_later(client, monkeypatch):
    now = [1000.0]
    monkeypatch.setattr(shared, "_clock", lambda: now[0])
    account = {"name": "A", "email": "guess@example.com", "password": "password123"}
    await client.post("/api/v1/auth/register", json=account)
    right = {"email": account["email"], "password": account["password"]}
    wrong = {**right, "password": "not-this-one"}

    for _ in range(MAX_FAILURES):
        assert (await client.post(LOGIN, json=wrong)).status_code == 401
    blocked = await client.post(LOGIN, json=right)
    assert blocked.status_code == 429
    assert blocked.json()["error"]["code"] == "TOO_MANY_ATTEMPTS"

    now[0] += WINDOW_SECONDS + 1
    assert (await client.post(LOGIN, json=right)).status_code == 200


def test_success_clears_failures_and_other_emails_are_separate():
    attempts = LoginAttempts(clock=lambda: 0.0)
    for _ in range(MAX_FAILURES):
        attempts.failed("a")
    attempts.check("b")
    with pytest.raises(ApiError):
        attempts.check("a")
    attempts.succeeded("a")
    attempts.check("a")


def test_memory_stays_bounded():
    attempts = LoginAttempts(clock=lambda: 0.0)
    for number in range(MAX_EMAILS + 5):
        attempts.failed(str(number))
    assert len(attempts._failures) == MAX_EMAILS
