"""Application entry point: python -m app.main or transcribe-api."""

import uvicorn
from fastapi import FastAPI

from app.api.endpoints import router

app = FastAPI()
app.include_router(router)


def main():
    uvicorn.run("app.main:app", host="127.0.0.1", port=8000)


if __name__ == "__main__":
    main()
