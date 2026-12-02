# FastAPI app (the API). Build from the repo root, which compose sets as the context:
#   docker build -f docker/app/Dockerfile .
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /app

# Dependencies first, so this layer is reused while only the code changes.
COPY requirements/prod.txt requirements.txt
RUN pip install -r requirements.txt

# The app itself, installed as a package (src/ layout from pyproject.toml).
COPY pyproject.toml .
COPY src/ src/
RUN pip install --no-deps .

# Run as an unprivileged user, not root.
RUN useradd --system --uid 10001 app
USER app

EXPOSE 8000

# Listen on all interfaces so the port is reachable from outside the container.
# (main.py's 127.0.0.1 is for local runs; this calls uvicorn directly instead.)
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
