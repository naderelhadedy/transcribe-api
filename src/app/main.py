"""Application entry point: python -m app.main or transcribe-api."""

from contextlib import asynccontextmanager

import uvicorn
from fastapi import FastAPI

from app.api.endpoints import router
from app.client import vllm


@asynccontextmanager
async def lifespan(app: FastAPI):
    yield
    # On shutdown: close the shared connections to vLLM.
    await vllm.close()


app = FastAPI(lifespan=lifespan)
app.include_router(router)


def main():
    uvicorn.run("app.main:app", host="127.0.0.1", port=8000)


if __name__ == "__main__":
    main()
