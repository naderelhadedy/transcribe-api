"""Token checks: what Auth0's client-credentials tokens must carry to be let in."""

from conftest import make_token, transcribe


def test_root_needs_no_token(client):
    assert client.get("/").status_code == 200


def test_valid_token_is_accepted(client):
    assert transcribe(client).status_code == 200


def test_missing_token_is_401(client):
    r = transcribe(client, token="")
    assert r.status_code == 401
    assert r.json()["error"]["type"] == "invalid_request_error"


def test_malformed_token_is_401(client):
    assert transcribe(client, token="abc").status_code == 401


def test_expired_token_is_401(client):
    assert transcribe(client, token=make_token(exp=1)).status_code == 401


def test_wrong_audience_is_401(client):
    assert transcribe(client, token=make_token(aud="https://other-api")).status_code == 401


def test_wrong_issuer_is_401(client):
    assert transcribe(client, token=make_token(iss="https://evil.example/")).status_code == 401


def test_token_without_permission_is_403(client):
    r = transcribe(client, token=make_token(scope="read:other"))
    assert r.status_code == 403
    assert "transcribe:access" in r.json()["error"]["message"]
