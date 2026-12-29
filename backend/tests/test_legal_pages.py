import pytest

from app.config import get_settings


async def test_privacy_policy_is_public_and_describes_collected_care_data(client):
    response = await client.get("/privacy")
    assert response.status_code == 200
    assert "text/html" in response.headers["content-type"]
    assert "Privacy Policy" in response.text
    assert "medication" in response.text.lower()
    assert "deletion" in response.text.lower()


async def test_account_deletion_help_is_public_without_sign_in(client):
    response = await client.get("/account-deletion")
    assert response.status_code == 200
    assert "Delete account" in response.text
    assert "without reinstalling" in response.text
    assert "Never send your password" in response.text


async def test_privacy_page_says_photos_stay_on_our_server(client):
    text = (await client.get("/privacy")).text
    assert "not sent to any AI company" in text
    assert "Anthropic" not in text
    assert "no name, account, medicine or error text" in text


@pytest.mark.parametrize(("reader_url", "says_ai"), [("", False), ("http://reader:8080", True)])
async def test_privacy_page_offers_ai_reading_only_where_there_is_a_reader(
    client, monkeypatch, reader_url, says_ai
):
    monkeypatch.setattr(get_settings(), "reader_url", reader_url)
    text = (await client.get("/privacy")).text
    assert ("whether AI may read it" in text) is says_ai
    assert "not sent to any AI company" in text
