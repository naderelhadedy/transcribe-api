"""Client for the vLLM server's OpenAI-compatible transcription endpoint."""

import os

import httpx

from app.config import get_settings

# Where vLLM runs, e.g. http://10.0.1.25:8000. Set by docker/app/compose.yaml.
VLLM_URL = os.environ.get("VLLM_URL", "").rstrip("/")
if not VLLM_URL:
    raise RuntimeError("VLLM_URL is not set (e.g. http://<gpu_private_ip>:8000)")

MODEL = get_settings().vllm_model

# Transcribing can take a while for long audio; connecting should be quick.
TIMEOUT = httpx.Timeout(300.0, connect=5.0)

# One shared client, so connections to vLLM are reused across requests.
_client = httpx.AsyncClient(base_url=VLLM_URL, timeout=TIMEOUT)


async def transcribe(audio: bytes, filename: str, content_type: str, language: str,
                     response_format: str) -> httpx.Response:
    """Send audio to vLLM and return its response, in the requested response_format.

    Raises httpx.TimeoutException, httpx.HTTPStatusError (vLLM answered with an
    error) or another httpx.HTTPError (vLLM unreachable).
    """
    response = await _client.post(
        "/v1/audio/transcriptions",
        files={"file": (filename, audio, content_type)},
        data={"model": MODEL, "language": language, "response_format": response_format},
    )
    response.raise_for_status()
    return response


async def close() -> None:
    """Close the shared client's connections. Called when the app shuts down."""
    await _client.aclose()
