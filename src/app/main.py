"""Application entry point: python -m app.main or transcribe-api."""

from contextlib import asynccontextmanager

import uvicorn
from fastapi import FastAPI
from fastapi.exceptions import RequestValidationError
from starlette.exceptions import HTTPException

from app.api import errors
from app.api.endpoints import router
from app import ratelimit
from app.client import vllm


@asynccontextmanager
async def lifespan(app: FastAPI):
    yield
    # On shutdown: close the shared connections to vLLM and Redis.
    await vllm.close()
    await ratelimit.close()


app = FastAPI(lifespan=lifespan)
app.include_router(router)
app.add_exception_handler(HTTPException, errors.http_exception_handler)
app.add_exception_handler(RequestValidationError, errors.validation_exception_handler)


def main():
    uvicorn.run("app.main:app", host="127.0.0.1", port=8000)


if __name__ == "__main__":
    main()
