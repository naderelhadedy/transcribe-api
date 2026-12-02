"""Transcribe one audio file through the deployed API with the OpenAI SDK.

Only base_url changes compared with calling OpenAI, which shows the API is
OpenAI-compatible. Credentials come from the repo's .env and are never printed.

Usage:
    python scripts/infer_model.py                 # the model's sample1.wav
    python scripts/infer_model.py path/to/audio.wav [--language ar]
Needs: pip install -r requirements/dev.txt (in the repo's venv)
"""

import argparse
import json
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path

from openai import OpenAI

REPO_ROOT = Path(__file__).resolve().parent.parent
MODEL = "CohereLabs/cohere-transcribe-arabic-07-2026"  # must match docker/vllm/compose.yaml
AUTH0_TOKEN_URL = "https://dev-de5a0qyozcpgq4s1.us.auth0.com/oauth/token"
AUDIENCE = "https://transcribe-api"
SAMPLE_URL = f"https://huggingface.co/{MODEL}/resolve/main/examples/sample1.wav"


def dotenv(name: str) -> str:
    for line in (REPO_ROOT / ".env").read_text(encoding="utf-8").splitlines():
        key, sep, value = line.partition("=")
        if sep and key.strip() == name and value.strip():
            return value.strip().strip("\"'")
    sys.exit(f"{name} is missing or empty in .env")


def auth0_token() -> str:
    body = json.dumps({
        "client_id": dotenv("AUTH0_CLIENT_ID"),
        "client_secret": dotenv("AUTH0_CLIENT_SECRET"),
        "audience": AUDIENCE,
        "grant_type": "client_credentials",
    }).encode()
    req = urllib.request.Request(AUTH0_TOKEN_URL, body, {"content-type": "application/json"})
    with urllib.request.urlopen(req, timeout=10) as res:
        return json.load(res)["access_token"]


def sample_audio() -> Path:
    # Same location as scripts/common.ps1, so the scripts share one download.
    path = Path(tempfile.gettempdir()) / "transcribe-api" / "sample1.wav"
    if not path.exists() or path.stat().st_size < 10_000:
        path.parent.mkdir(parents=True, exist_ok=True)
        req = urllib.request.Request(SAMPLE_URL, headers={"Authorization": f"Bearer {dotenv('HF_TOKEN')}"})
        with urllib.request.urlopen(req, timeout=60) as res:
            path.write_bytes(res.read())
    return path


def app_ip() -> str:
    out = subprocess.run(
        ["terraform", f"-chdir={REPO_ROOT / 'terraform'}", "output", "-raw", "app_public_ip"],
        capture_output=True, text=True,
    )
    if out.returncode != 0 or not out.stdout.strip():
        sys.exit("terraform output app_public_ip is empty: run /provision first")
    return out.stdout.strip()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("audio", nargs="?", type=Path, help="audio file (default: the model's sample1.wav)")
    parser.add_argument("--language", default="ar")
    args = parser.parse_args()

    audio = args.audio or sample_audio()
    base_url = f"http://{app_ip()}:8000/v1"
    client = OpenAI(base_url=base_url, api_key=auth0_token())  # the SDK sends it as the Bearer token

    print(f"POST {base_url}/audio/transcriptions  file={audio.name}  language={args.language}")
    with audio.open("rb") as f:
        result = client.audio.transcriptions.create(model=MODEL, file=f, language=args.language)
    print(result.text)


if __name__ == "__main__":
    main()
