"""Transcribe one audio file through the deployed API with the OpenAI SDK.

Only base_url changes compared with calling OpenAI, which shows the API is
OpenAI-compatible. Credentials come from the repo's .env and are never printed.

Usage:
    python scripts/call_transcribe_api.py      # samples/sample-below-5MB.m4a
    python scripts/call_transcribe_api.py path/to/audio.wav [--language ar]
Needs: pip install -r requirements/dev.txt (in the repo's venv)
"""

import argparse
import json
import subprocess
import sys
import urllib.request
from pathlib import Path

from openai import OpenAI

REPO_ROOT = Path(__file__).resolve().parent.parent
MODEL = "CohereLabs/cohere-transcribe-arabic-07-2026"  # must match docker/vllm/compose.yaml
AUTH0_TOKEN_URL = "https://dev-de5a0qyozcpgq4s1.us.auth0.com/oauth/token"
AUDIENCE = "https://transcribe-api"
DEFAULT_AUDIO = REPO_ROOT / "samples" / "sample-below-5MB.m4a"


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


def tf_output(name: str) -> str:
    out = subprocess.run(
        ["terraform", f"-chdir={REPO_ROOT / 'terraform'}", "output", "-raw", name],
        capture_output=True, text=True,
    )
    if out.returncode != 0 or not out.stdout.strip():
        sys.exit(f"terraform output {name} is empty: create the infrastructure first (docs/runbook.md, step 2)")
    return out.stdout.strip()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("audio", nargs="?", type=Path, default=DEFAULT_AUDIO,
                        help=f"audio file (default: {DEFAULT_AUDIO.relative_to(REPO_ROOT)})")
    parser.add_argument("--language", default="ar")
    args = parser.parse_args()

    audio = args.audio
    if not audio.is_file():
        sys.exit(f"Audio file not found: {audio}")
    base_url = f"http://{tf_output('app_public_ip')}:8000/v1"
    client = OpenAI(base_url=base_url, api_key=auth0_token())  # the SDK sends it as the Bearer token

    print(f"POST {base_url}/audio/transcriptions  file={audio.name}  language={args.language}")
    with audio.open("rb") as f:
        result = client.audio.transcriptions.create(model=MODEL, file=f, language=args.language)
    print(result.text)


if __name__ == "__main__":
    main()
