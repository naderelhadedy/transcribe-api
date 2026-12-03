"""POST /v1/audio/transcriptions: request checks, and how vLLM's answers are passed on."""

import httpx

from app.api.endpoints import MAX_AUDIO_BYTES
from conftest import bearer, make_token, transcribe


def test_transcription_passes_vllm_answer_through(client, fake_vllm):
    r = transcribe(client, language="ar")
    assert r.status_code == 200
    assert r.json() == {"text": "مرحبا"}
    assert fake_vllm.calls[0]["audio"] == b"fake audio bytes"
    assert fake_vllm.calls[0]["filename"] == "clip.m4a"


def test_language_defaults_to_arabic(client, fake_vllm):
    transcribe(client)
    assert fake_vllm.calls[0]["language"] == "ar"


def test_text_response_format_is_passed_on(client, fake_vllm):
    fake_vllm.result = httpx.Response(200, text="مرحبا", headers={"content-type": "text/plain"})
    r = transcribe(client, response_format="text")
    assert r.text == "مرحبا"
    assert fake_vllm.calls[0]["response_format"] == "text"


def test_wrong_model_is_400(client, fake_vllm):
    r = transcribe(client, model="whisper-1")
    assert r.status_code == 400
    assert "not available" in r.json()["error"]["message"]
    assert not fake_vllm.calls


def test_stream_is_400(client, fake_vllm):
    assert transcribe(client, stream="true").status_code == 400
    assert not fake_vllm.calls


def test_file_at_the_limit_is_accepted(client):
    r = transcribe(client, files=("big.m4a", b"0" * MAX_AUDIO_BYTES, "audio/mp4"))
    assert r.status_code == 200


def test_file_over_the_limit_is_413_and_never_sent(client, fake_vllm):
    r = transcribe(client, files=("big.m4a", b"0" * (MAX_AUDIO_BYTES + 1), "audio/mp4"))
    assert r.status_code == 413
    assert not fake_vllm.calls


def test_missing_model_field_is_400_in_openai_format(client):
    r = client.post("/v1/audio/transcriptions", files={"file": ("a.m4a", b"x", "audio/mp4")},
                    headers=bearer(make_token()))
    assert r.status_code == 400
    assert r.json()["error"]["param"] == "model"


def _vllm_error(status_code, **kwargs):
    request = httpx.Request("POST", "http://vllm.test:8000/v1/audio/transcriptions")
    response = httpx.Response(status_code, request=request, **kwargs)
    return httpx.HTTPStatusError("error", request=request, response=response)


def test_vllm_rejecting_audio_is_400_with_its_reason(client, fake_vllm):
    fake_vllm.error = _vllm_error(400, json={"error": {"message": "Invalid audio file"}})
    r = transcribe(client)
    assert r.status_code == 400
    assert r.json()["error"]["message"] == "Invalid audio file"


def test_vllm_4xx_without_a_message_is_400(client, fake_vllm):
    fake_vllm.error = _vllm_error(400, text="not json")
    r = transcribe(client)
    assert r.status_code == 400
    assert r.json()["error"]["message"] == "Transcription service rejected the audio"


def test_vllm_5xx_is_502(client, fake_vllm):
    fake_vllm.error = _vllm_error(500)
    r = transcribe(client)
    assert r.status_code == 502
    assert r.json()["error"]["type"] == "server_error"


def test_vllm_timeout_is_504(client, fake_vllm):
    fake_vllm.error = httpx.ReadTimeout("slow")
    assert transcribe(client).status_code == 504


def test_vllm_unreachable_is_502(client, fake_vllm):
    fake_vllm.error = httpx.ConnectError("refused")
    assert transcribe(client).status_code == 502
