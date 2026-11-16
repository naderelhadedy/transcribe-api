from fastapi import APIRouter, Form, File, UploadFile, Depends

from app.auth.jwt import validate_token

router = APIRouter()


@router.get("/")
async def root():
    return {"message": "Service is working"}

@router.post("/transcribe")
async def transcribe(audio: UploadFile = File( ... ), lang: str = Form("ar"), claims: dict = Depends(validate_token)):
    filename = audio.filename
    content_type = audio.content_type
    contents = await audio.read()
    return {"filename": filename, "content_type": content_type, "language": lang}

