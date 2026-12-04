"""Token bucket per caller: 3 requests at once, then 1 more every 20 seconds."""

from types import SimpleNamespace

import redis.asyncio as redis

from app import ratelimit
from conftest import make_token, transcribe

LIMIT = ratelimit.LIMIT


def test_burst_up_to_the_limit_then_429(client):
    token = make_token()
    codes = [transcribe(client, token=token).status_code for _ in range(LIMIT + 1)]
    assert codes == [200] * LIMIT + [429]


def test_429_has_retry_after_and_openai_error(client):
    token = make_token()
    for _ in range(LIMIT):
        transcribe(client, token=token)
    r = transcribe(client, token=token)
    assert r.status_code == 429
    assert r.headers["Retry-After"] == "20"
    assert r.json()["error"]["type"] == "invalid_request_error"


def test_callers_have_separate_buckets(client):
    a, b = make_token(azp="client-a"), make_token(azp="client-b")
    for _ in range(LIMIT):
        transcribe(client, token=a)
    assert transcribe(client, token=a).status_code == 429
    assert transcribe(client, token=b).status_code == 200


def test_one_token_comes_back_every_20_seconds(client, monkeypatch):
    now = [1_000_000.0]
    # Fake the clock for the rate limiter only, so the token's expiry check still uses real time.
    monkeypatch.setattr(ratelimit, "time", SimpleNamespace(time=lambda: now[0]))
    token = make_token()
    for _ in range(LIMIT):
        transcribe(client, token=token)
    now[0] += 19
    assert transcribe(client, token=token).status_code == 429
    now[0] += 1  # 20 s after the burst: exactly one token is back
    assert transcribe(client, token=token).status_code == 200
    assert transcribe(client, token=token).status_code == 429


def test_redis_down_lets_requests_through(client, monkeypatch):
    async def broken(**kwargs):
        raise redis.ConnectionError("down")
    monkeypatch.setattr(ratelimit, "_TAKE_TOKEN", broken)
    assert transcribe(client).status_code == 200
