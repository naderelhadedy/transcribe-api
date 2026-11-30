"""Client for the vLLM server's OpenAI-compatible transcription endpoint."""

import os

import httpx

# Where vLLM runs, e.g. http://10.0.1.25:8000. Set by docker/app/compose.yaml.
VLLM_URL = os.environ.get("VLLM_URL", "").rstrip("/")
if not VLLM_URL:
    raise RuntimeError("VLLM_URL is not set (e.g. http://<gpu_private_ip>:8000)")

# Must match --model in docker/vllm/compose.yaml.
MODEL = "CohereLabs/cohere-transcribe-arabic-07-2026"

# Transcribing can take a while for long audio; connecting should be quick.
TIMEOUT = httpx.Timeout(300.0, connect=5.0)

# One shared client, so connections to vLLM are reused across requests.
_client = httpx.AsyncClient(base_url=VLLM_URL, timeout=TIMEOUT)


async def transcribe(audio: bytes, filename: str, content_type: str, language: str) -> str:
    """Send audio to vLLM and return the transcribed text.

    Raises httpx.TimeoutException, httpx.HTTPStatusError (vLLM answered with an
    error) or another httpx.HTTPError (vLLM unreachable).
    """
    response = await _client.post(
        "/v1/audio/transcriptions",
        files={"file": (filename, audio, content_type)},
        data={"model": MODEL, "language": language, "response_format": "json"},
    )
    response.raise_for_status()
    return response.json()["text"]


async def close() -> None:
    """Close the shared client's connections. Called when the app shuts down."""
    await _client.aclose()
