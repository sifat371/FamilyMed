"""A small family to test sharing with, built through the public API."""

from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4
from zoneinfo import ZoneInfo

from app.auth.account_deletion import delete_account
from app.db import async_session_factory
from app.users.models import User

DHAKA = ZoneInfo("Asia/Dhaka")


class Account:
    def __init__(self, client, body):
        self._client = client
        self.id = UUID(body["user"]["id"])
        self.token = body["access_token"]
        self._headers = {"Authorization": f"Bearer {self.token}"}

    async def call(self, method, path, expect=200, **json):
        response = await self._client.request(
            method, f"/api/v1{path}", headers=self._headers, json=json or None
        )
        assert response.status_code == expect, response.text
        return response.json() if response.content else None

    async def refused(self, method, path, status, error, **json):
        body = await self.call(method, path, expect=status, **json)
        assert body["error"]["code"] == error


async def sign_up(client, name):
    response = await client.post(
        "/api/v1/auth/register",
        json={"name": name, "email": f"{uuid4()}@example.com", "password": "password123"},
    )
    assert response.status_code == 201
    return Account(client, response.json())


async def add_person(account, name="Amma"):
    return await account.call(
        "POST",
        "/family-members",
        201,
        name=name,
        relationship="mother",
        preferred_language="bn",
        timezone="Asia/Dhaka",
    )


async def add_routine(account, member_id, *times, name="Napa"):
    """A daily routine that begins tomorrow, so that no test depends on the hour."""
    first_day = (datetime.now(UTC).astimezone(DHAKA) + timedelta(days=1)).date()
    medicine = await account.call(
        "POST",
        f"/family-members/{member_id}/medications",
        201,
        display_name=name,
        start_date=first_day.isoformat(),
    )
    await account.call(
        "POST",
        f"/member-medications/{medicine['id']}/schedules",
        201,
        meal_relation="after_food",
        timezone="Asia/Dhaka",
        start_date=first_day.isoformat(),
        times=[
            {"period": "custom", "local_time": at, "quantity": "1", "unit": "tablet"}
            for at in times
        ],
    )
    return medicine, first_day


async def invite(owner, role, member_id=None):
    family = (await owner.call("GET", "/families"))[0]
    extra = {"family_member_id": member_id} if member_id else {}
    return await owner.call(
        "POST", f"/families/{family['id']}/invitations", 201, role=role, **extra
    )


async def join(owner, guest, role, member_id=None):
    code = (await invite(owner, role, member_id))["code"]
    await guest.call("POST", "/family-invitations/accept", code=code)
    return (await owner.call("GET", "/families"))[0]["id"]


def dhaka(day, hour, minute=0):
    return datetime(day.year, day.month, day.day, hour, minute, tzinfo=DHAKA).astimezone(UTC)


async def forget(*accounts):
    """Removes what a test with `real_client` really saved."""
    async with async_session_factory() as session:
        for account in accounts:
            user = await session.get(User, account.id)
            user.google_subject = f"test-{user.id}"
            await delete_account(session, user, google_subject=user.google_subject)
