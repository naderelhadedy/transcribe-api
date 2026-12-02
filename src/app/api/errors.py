"""Return every error in OpenAI's format, so OpenAI SDK clients can read it:
{"error": {"message": ..., "type": ..., "param": ..., "code": ...}}
"""

from fastapi import Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException


def _error_response(status_code: int, message: str, param: str | None = None,
                    headers: dict | None = None) -> JSONResponse:
    error_type = "server_error" if status_code >= 500 else "invalid_request_error"
    return JSONResponse(
        status_code=status_code,
        content={"error": {"message": message, "type": error_type, "param": param, "code": None}},
        headers=headers,
    )


async def http_exception_handler(request: Request, exc: HTTPException) -> JSONResponse:
    # Keeps headers such as WWW-Authenticate on a 401.
    return _error_response(exc.status_code, str(exc.detail), headers=exc.headers)


async def validation_exception_handler(request: Request, exc: RequestValidationError) -> JSONResponse:
    # A missing or malformed form field. OpenAI answers these with 400, not 422.
    first = exc.errors()[0]
    param = str(first["loc"][-1]) if first.get("loc") else None
    return _error_response(400, f"{param}: {first['msg']}" if param else first["msg"], param=param)
