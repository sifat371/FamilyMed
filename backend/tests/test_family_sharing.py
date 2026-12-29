from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

import pytest
from sqlalchemy import select, update

from app.doses.models import ScheduledDose
from app.families.models import Family, FamilyInvitation, FamilyMember
from app.families.sharing import wrong_codes
from app.medications.models import MemberMedication
from tests.care_helpers import DHAKA, add_person, add_routine, invite, join, sign_up


async def _names(account):
    return {item["name"] for item in await account.call("GET", "/family-members")}


async def test_own_phone_shows_only_that_person_and_can_mark_their_dose(client):
    rafi, amma = await sign_up(client, "Rafi"), await sign_up(client, "Amma")
    mother, father = await add_person(rafi), await add_person(rafi, "Abba")
    await add_routine(rafi, mother["id"], "08:00")
    other_medicine, _ = await add_routine(rafi, father["id"], "09:00", name="Seclo")

    code = (await invite(rafi, "self", mother["id"]))["code"]
    seen = await amma.call("POST", "/family-invitations/preview", code=code)
    assert (seen["invited_by_name"], seen["people"], seen["seen_by"]) == (
        "Rafi",
        ["Amma"],
        ["Rafi"],
    )
    assert await _names(amma) == set()  # looking at the code shares nothing yet

    await amma.call("POST", "/family-invitations/accept", code=code)
    assert await _names(amma) == {"Amma"}
    await amma.refused(
        "GET", f"/family-members/{father['id']}", 404, "FAMILY_MEMBER_NOT_FOUND"
    )
    await amma.refused(
        "GET", f"/member-medications/{other_medicine['id']}", 404, "MEDICATION_NOT_FOUND"
    )
    # Her phone rings, for her medicines only.
    feed = await amma.call("GET", "/reminder-doses")
    assert feed and {dose["family_member_id"] for dose in feed} == {mother["id"]}

    await amma.call(
        "POST",
        f"/doses/{feed[0]['id']}/taken",
        client_action_id="7f0c3b0e-0000-4000-8000-000000000001",
        occurred_at=datetime.now(UTC).isoformat(),
    )
    # What she did on her phone is on his, with her name.
    day = feed[0]["scheduled_local_date"]
    history = await rafi.call(
        "GET", f"/family-members/{mother['id']}/history?from={day}&to={day}"
    )
    dose = history["days"][0]["doses"][0]
    assert dose["status"] == "taken"
    assert dose["events"][-1]["performed_by_name"] == "Amma"


async def test_a_change_by_the_carer_reaches_the_own_phone(client):
    rafi, amma = await sign_up(client, "Rafi"), await sign_up(client, "Amma")
    mother = await add_person(rafi)
    await join(rafi, amma, "self", mother["id"])
    assert await amma.call("GET", "/reminder-doses") == []
    await add_routine(rafi, mother["id"], "08:00")
    assert await amma.call("GET", "/reminder-doses")


@pytest.mark.parametrize("role,may_change", [("caregiver", True), ("viewer", False)])
async def test_helpers_see_everyone_and_only_carers_change(client, role, may_change):
    rafi, helper = await sign_up(client, "Rafi"), await sign_up(client, "Mitu")
    mother, _ = await add_person(rafi), await add_person(rafi, "Abba")
    family_id = await join(rafi, helper, role)
    assert await _names(helper) == {"Amma", "Abba"}

    change = ("PATCH", f"/family-members/{mother['id']}")
    if may_change:
        await helper.call(*change, name="Ma")
    else:
        await helper.refused(*change, 404, "FAMILY_MEMBER_NOT_FOUND", name="Ma")
    # Only the owner decides who else comes in.
    await helper.refused(
        "POST", f"/families/{family_id}/invitations", 404, "FAMILY_NOT_FOUND", role="viewer"
    )
    await helper.refused(
        "DELETE", f"/families/{family_id}/people/{rafi.id}", 404, "FAMILY_NOT_FOUND"
    )


async def test_a_code_works_once_and_can_be_typed_loosely(client, db_session):
    rafi, mitu, other = [await sign_up(client, name) for name in ("Rafi", "Mitu", "Other")]
    created = await invite(rafi, "viewer")
    stored = await db_session.scalar(
        select(FamilyInvitation.code_hash).where(FamilyInvitation.id == created["id"])
    )
    assert created["code"].replace("-", "") not in stored
    await rafi.refused(
        "POST",
        "/family-invitations/accept",
        409,
        "ALREADY_IN_FAMILY",
        code=created["code"],
    )
    await mitu.call(
        "POST", "/family-invitations/accept", code=f" {created['code'].lower().replace('-', ' ')} "
    )
    await other.refused(
        "POST", "/family-invitations/accept", 404, "INVITATION_NOT_FOUND", code=created["code"]
    )


async def test_old_and_cancelled_codes_do_nothing(client, db_session):
    rafi, mitu = await sign_up(client, "Rafi"), await sign_up(client, "Mitu")
    family = (await rafi.call("GET", "/families"))[0]
    cancelled = await invite(rafi, "viewer")
    await rafi.call("DELETE", f"/families/{family['id']}/invitations/{cancelled['id']}", 204)
    old = await invite(rafi, "viewer")
    await db_session.execute(
        update(FamilyInvitation).values(expires_at=datetime.now(UTC) - timedelta(seconds=1))
    )
    for code in (cancelled["code"], old["code"]):
        await mitu.refused(
            "POST", "/family-invitations/preview", 404, "INVITATION_NOT_FOUND", code=code
        )
    assert (await rafi.call("GET", "/families"))[0]["invitations"] == []


async def test_guessing_codes_is_stopped(client):
    guesser = await sign_up(client, "Guesser")
    for _ in range(10):
        await guesser.refused(
            "POST", "/family-invitations/preview", 404, "INVITATION_NOT_FOUND", code="AAAA-AAAA"
        )
    await guesser.refused(
        "POST", "/family-invitations/preview", 429, "TOO_MANY_ATTEMPTS", code="AAAA-AAAA"
    )
    wrong_codes.succeeded(str(guesser.id))


async def test_one_person_has_one_own_phone(client):
    rafi, amma, stranger = [await sign_up(client, name) for name in ("Rafi", "Amma", "X")]
    mother = await add_person(rafi)
    second = await invite(rafi, "self", mother["id"])
    family_id = await join(rafi, amma, "self", mother["id"])
    await rafi.refused(
        "POST",
        f"/families/{family_id}/invitations",
        409,
        "ALREADY_LINKED",
        role="self",
        family_member_id=mother["id"],
    )
    await stranger.refused(
        "POST", "/family-invitations/accept", 409, "ALREADY_LINKED", code=second["code"]
    )


async def test_nobody_is_invited_into_a_person_of_another_family(client):
    rafi, other = await sign_up(client, "Rafi"), await sign_up(client, "Other")
    theirs = await add_person(other)
    family = (await rafi.call("GET", "/families"))[0]
    await rafi.refused(
        "POST",
        f"/families/{family['id']}/invitations",
        404,
        "FAMILY_MEMBER_NOT_FOUND",
        role="self",
        family_member_id=theirs["id"],
    )


async def test_either_side_can_end_it(client):
    rafi, amma, mitu = [await sign_up(client, name) for name in ("Rafi", "Amma", "Mitu")]
    mother = await add_person(rafi)
    family_id = await join(rafi, amma, "self", mother["id"])
    await join(rafi, mitu, "caregiver")
    await rafi.call(
        "PUT", f"/family-members/{mother['id']}/alert", user_id=str(mitu.id), after_minutes=30
    )

    await rafi.call("DELETE", f"/families/{family_id}/people/{mitu.id}", 204)
    assert await _names(mitu) == set()
    member = await rafi.call("GET", f"/family-members/{mother['id']}")
    # Mitu no longer hears about it, but the alert itself stays on.
    assert (member["alert_user_id"], member["alert_after_minutes"]) == (None, 30)
    assert [event["kind"] for event in await mitu.call("GET", "/care-events")] == ["removed"]

    await amma.call("DELETE", f"/families/{family_id}/people/{amma.id}", 204)
    assert await _names(amma) == set()
    assert await amma.call("GET", "/reminder-doses") == []
    member = await rafi.call("GET", f"/family-members/{mother['id']}")
    assert (member["linked_user_id"], member["alert_after_minutes"]) == (None, None)
    kinds = [event["kind"] for event in await rafi.call("GET", "/care-events")]
    assert kinds == ["person_joined", "person_joined", "person_left"]

    await join(rafi, amma, "self", mother["id"])  # and she can come back
    assert await _names(amma) == {"Amma"}


async def test_the_owner_hands_over_before_leaving(client, db_session):
    rafi, mitu = await sign_up(client, "Rafi"), await sign_up(client, "Mitu")
    mother = await add_person(rafi)
    medicine, _ = await add_routine(rafi, mother["id"], "08:00")
    family_id = await join(rafi, mitu, "caregiver")
    me = f"/families/{family_id}/people/{rafi.id}"
    await rafi.refused("DELETE", me, 409, "OWNER_CANNOT_LEAVE")
    await rafi.refused(
        "POST", "/auth/me/delete", 409, "FAMILY_STILL_SHARED", password="password123"
    )

    await rafi.call("PUT", f"/families/{family_id}/owner", 204, user_id=str(mitu.id))
    await rafi.call("POST", "/auth/me/delete", 204, password="password123")
    # The records stay with the family; only his name is gone.
    assert await _names(mitu) == {"Amma"}
    assert len(await mitu.call("GET", "/family-members")) == 1
    creators = await db_session.execute(
        select(MemberMedication.created_by_user_id, Family.created_by_user_id)
        .join(FamilyMember, FamilyMember.id == MemberMedication.family_member_id)
        .join(Family, Family.id == FamilyMember.family_id)
        .where(FamilyMember.id == mother["id"])
    )
    assert creators.one() == (None, mitu.id)
    assert await mitu.call("GET", f"/member-medications/{medicine['id']}")


async def test_a_parent_who_deletes_their_account_leaves_the_family_intact(client):
    rafi, amma = await sign_up(client, "Rafi"), await sign_up(client, "Amma")
    mother = await add_person(rafi)
    await join(rafi, amma, "self", mother["id"])
    await add_routine(amma, mother["id"], "08:00")
    await amma.call("POST", "/auth/me/delete", 204, password="password123")
    assert await _names(rafi) == {"Amma"}
    left = (await rafi.call("GET", "/care-events"))[-1]
    assert (left["kind"], left["actor_name"]) == ("person_left", None)


async def test_the_alert_goes_to_somebody_else_who_can_see_the_records(client):
    rafi, amma, stranger = [await sign_up(client, name) for name in ("Rafi", "Amma", "X")]
    mother = await add_person(rafi)
    await join(rafi, amma, "self", mother["id"])
    path = f"/family-members/{mother['id']}/alert"
    for person in (amma, stranger):
        await rafi.refused(
            "PUT", path, 422, "ALERT_PERSON_INVALID", user_id=str(person.id), after_minutes=60
        )
    await amma.call("PUT", path, after_minutes=None)  # it is her say too
    member = await rafi.call("GET", f"/family-members/{mother['id']}")
    assert member["alert_after_minutes"] is None


async def test_today_says_who_answered_and_what_this_phone_may_change(client, db_session):
    rafi, amma, mitu = [await sign_up(client, name) for name in ("Rafi", "Amma", "Mitu")]
    mother = await add_person(rafi)
    await add_routine(rafi, mother["id"], "08:00")
    await join(rafi, amma, "self", mother["id"])
    await join(rafi, mitu, "viewer")
    # The routine begins tomorrow; move its first dose to today.
    dose = await db_session.scalar(
        select(ScheduledDose)
        .where(ScheduledDose.family_member_id == UUID(mother["id"]))
        .order_by(ScheduledDose.scheduled_at)
        .limit(1)
    )
    dose.scheduled_local_date = datetime.now(DHAKA).date()
    dose.scheduled_at = datetime.now(UTC) - timedelta(minutes=1)
    dose.status = "pending"
    await db_session.commit()

    async def today(account):
        (group,) = await account.call("GET", "/today")
        (seen,) = [item for item in group["doses"] if item["id"] == str(dose.id)]
        assert group["has_own_phone"] == (account is not amma)
        return group["my_role"], seen["answered_by_name"], seen["answered_by_user_id"]

    assert await today(rafi) == ("owner", None, None)
    await amma.call(
        "POST",
        f"/doses/{dose.id}/taken",
        client_action_id=str(uuid4()),
        occurred_at=datetime.now(UTC).isoformat(),
    )
    assert await today(rafi) == ("owner", "Amma", str(amma.id))
    assert await today(amma) == ("self", "Amma", str(amma.id))
    assert await today(mitu) == ("viewer", "Amma", str(amma.id))


async def test_the_stamp_changes_only_for_those_it_concerns(client):
    rafi, amma, stranger = [await sign_up(client, name) for name in ("Rafi", "Amma", "Other")]
    mother = await add_person(rafi)
    await join(rafi, amma, "self", mother["id"])

    async def stamps():
        return [
            (await account.call("GET", "/care-events/plan-stamp"))["stamp"]
            for account in (rafi, amma, stranger)
        ]

    before = await stamps()
    assert await stamps() == before
    await add_routine(rafi, mother["id"], "08:00")
    after = await stamps()
    assert after[0] != before[0] and after[1] != before[1] and after[2] == before[2]


async def test_only_one_phone_rings_and_the_reminders_come_back(client):
    rafi, amma = await sign_up(client, "Rafi"), await sign_up(client, "Amma")
    mother = await add_person(rafi)
    url = f"/family-members/{mother['id']}/notification-preference"
    await rafi.call("PATCH", url, enabled=True)

    family_id = await join(rafi, amma, "self", mother["id"])
    assert (await amma.call("GET", url))["enabled"] is True
    assert (await rafi.call("GET", url))["enabled"] is False

    await rafi.call("DELETE", f"/families/{family_id}/people/{amma.id}", 204)
    assert (await rafi.call("GET", url))["enabled"] is True
