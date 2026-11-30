import httpx
from fastapi import APIRouter, Form, File, UploadFile, Depends, HTTPException, status

from app.auth.jwt import validate_token
from app.client import vllm

router = APIRouter()

# vLLM's default limit for transcription uploads. Larger files are refused here,
# before they are sent to the GPU instance.
MAX_AUDIO_BYTES = 25 * 1024 * 1024


@router.get("/")
async def root():
    return {"message": "Service is working"}

@router.post("/transcribe")
async def transcribe(audio: UploadFile = File( ... ), lang: str = Form("ar"), claims: dict = Depends(validate_token)):
    filename = audio.filename or "audio"
    content_type = audio.content_type or "application/octet-stream"

    # Read at most one byte over the limit: enough to tell the file is too large.
    contents = await audio.read(MAX_AUDIO_BYTES + 1)
    if len(contents) > MAX_AUDIO_BYTES:
        raise HTTPException(
            status_code=status.HTTP_413_CONTENT_TOO_LARGE,
            detail=f"Audio file is larger than {MAX_AUDIO_BYTES // (1024 * 1024)} MB"
        )

    try:
        text = await vllm.transcribe(contents, filename, content_type, lang)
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

    return {"text": text, "language": lang, "filename": filename}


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
