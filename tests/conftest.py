"""Shared fixtures. Everything runs offline: no Auth0, Redis or vLLM is contacted.

- Tokens are signed with a test RSA key, and the JWKS lookup returns that key.
- Redis is fakeredis, which runs the real rate-limit Lua script.
- vLLM is replaced by a fake transcribe() that each test can configure.
"""

import os
import time

os.environ.setdefault("VLLM_URL", "http://vllm.test:8000")  # read when app.client.vllm is imported

import fakeredis
import httpx
import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import rsa
from fastapi.testclient import TestClient

from app import ratelimit
from app.auth import jwt as auth
from app.client import vllm
from app.main import app

MODEL = vllm.MODEL
AUDIO = ("clip.m4a", b"fake audio bytes", "audio/mp4")

_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)


class _SigningKey:
    key = _key.public_key()


def make_token(scope="transcribe:access", azp="client-a", **overrides) -> str:
    now = int(time.time())
    claims = {"iss": auth.ISSUER, "aud": auth.AUDIENCE, "sub": f"{azp}@clients", "azp": azp,
              "scope": scope, "iat": now, "nbf": now, "exp": now + 300}
    claims.update(overrides)
    return jwt.encode(claims, _key, algorithm="RS256")


def bearer(token: str) -> dict:
    return {"Authorization": f"Bearer {token}"}


class FakeVllm:
    """Stands in for vllm.transcribe: records calls, returns or raises what a test sets."""

    def __init__(self):
        self.calls = []
        self.result = httpx.Response(200, json={"text": "مرحبا"})
        self.error = None

    async def __call__(self, audio, filename, content_type, language, response_format):
        self.calls.append({"audio": audio, "filename": filename, "language": language,
                           "response_format": response_format})
        if self.error:
            raise self.error
        return self.result


@pytest.fixture(autouse=True)
def offline(monkeypatch):
    monkeypatch.setattr(auth.jwk_client, "get_signing_key_from_jwt", lambda token: _SigningKey)
    fake_redis = fakeredis.FakeAsyncRedis()
    monkeypatch.setattr(ratelimit, "_TAKE_TOKEN", fake_redis.register_script(ratelimit._TAKE_TOKEN.script))
    fake_vllm = FakeVllm()
    monkeypatch.setattr(vllm, "transcribe", fake_vllm)
    return fake_vllm


@pytest.fixture
def fake_vllm(offline):
    return offline


@pytest.fixture
def client():
    # No "with": the app's shutdown would close the real (unused) Redis and vLLM clients.
    return TestClient(app)


def transcribe(client, token=None, files=None, **fields):
    data = {"model": MODEL, **fields}
    headers = bearer(token if token is not None else make_token())
    return client.post("/v1/audio/transcriptions", files={"file": files or AUDIO}, data=data,
                       headers=headers if token != "" else {})
