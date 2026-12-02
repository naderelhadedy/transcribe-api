import httpx
from fastapi import APIRouter, Form, File, UploadFile, Depends, HTTPException, Response, status

from app.client import vllm
from app.ratelimit import rate_limit

router = APIRouter()

# vLLM's default limit for transcription uploads. Larger files are refused here,
# before they are sent to the GPU instance.
MAX_AUDIO_BYTES = 25 * 1024 * 1024


@router.get("/")
async def root():
    return {"message": "Service is working"}

# Same path and form fields as OpenAI's API, so OpenAI SDKs work with only base_url changed.
@router.post("/v1/audio/transcriptions")
async def create_transcription(
    file: UploadFile = File( ... ),
    model: str = Form( ... ),
    language: str = Form("ar"),
    response_format: str = Form("json"),
    stream: bool = Form(False),
    claims: dict = Depends(rate_limit),  # checks the token, then the rate limit
):
    if model != vllm.MODEL:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Model '{model}' is not available. This API serves '{vllm.MODEL}'."
        )
    if stream:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Streaming is not supported yet. Send stream=false."
        )

    filename = file.filename or "audio"
    content_type = file.content_type or "application/octet-stream"

    # Read at most one byte over the limit: enough to tell the file is too large.
    contents = await file.read(MAX_AUDIO_BYTES + 1)
    if len(contents) > MAX_AUDIO_BYTES:
        raise HTTPException(
            status_code=status.HTTP_413_CONTENT_TOO_LARGE,
            detail=f"Audio file is larger than {MAX_AUDIO_BYTES // (1024 * 1024)} MB"
        )

    try:
        result = await vllm.transcribe(contents, filename, content_type, language, response_format)
    except httpx.TimeoutException:
        raise HTTPException(
            status_code=status.HTTP_504_GATEWAY_TIMEOUT,
            detail="Transcription service timed out"
        )
    except httpx.HTTPStatusError as e:
        # vLLM rejected the request (e.g. unreadable audio): pass its reason on.
        if e.response.is_client_error:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=_vllm_error_message(e.response)
            )
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="Transcription service failed"
        )
    except httpx.HTTPError:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="Transcription service is unavailable"
        )

    # vLLM already answers in OpenAI's format (JSON, or plain text for "text"): pass it on.
    return Response(content=result.content, media_type=result.headers.get("content-type"))


def _vllm_error_message(response: httpx.Response) -> str:
    """Pull the human-readable message out of a vLLM error response."""
    try:
        body = response.json()
    except ValueError:
        return "Transcription service rejected the audio"
    error = body.get("error", body) if isinstance(body, dict) else {}
    if isinstance(error, dict) and error.get("message"):
        return str(error["message"])
    return "Transcription service rejected the audio"
