"""Run the runbook's 9 live checks against the deployed API.

Every request goes from this machine over the internet to the app's public IP, so it takes
a real caller's path (internet -> app -> vLLM). Credentials come from the repo's .env and
are never printed.

Usage:
    python scripts/run_e2e_tests.py  # exit code 1 if any check fails
Takes 2-3 minutes: it waits for rate-limit tokens between checks, and 60 s before the
rate-limit check so the bucket is full.
Needs: pip install -r requirements/dev.txt (in the repo's venv)
"""

import json
import subprocess
import sys
import time
from pathlib import Path

import httpx

from call_transcribe_api import MODEL, REPO_ROOT, auth0_token, tf_output

REGION = "us-east-1"
SAMPLE = REPO_ROOT / "samples" / "sample-below-5MB.m4a"
BIG_FILE = REPO_ROOT / "samples" / "sample-above-5MB.m4a"  # over the API's 5 MB limit
NOT_AUDIO = REPO_ROOT / "README.md"
RATE_LIMIT = 3  # requests per minute per caller, as in src/app/config.py


def send(url: str, token: str | None, file: Path = SAMPLE, model: str = MODEL,
         wait_if_limited: bool = True) -> tuple[str, str]:
    """POST a transcription; returns (status code, body).

    Checks 2-7 each spend a rate-limit token, more than the bucket holds, so on a 429
    this waits the Retry-After seconds and tries again, unless wait_if_limited is False.
    """
    headers = {"Authorization": f"Bearer {token}"} if token else {}
    while True:
        with file.open("rb") as f:
            r = httpx.post(url, headers=headers, timeout=360,
                           files={"file": (file.name, f)}, data={"model": model, "language": "ar"})
        if r.status_code != 429 or not wait_if_limited:
            return str(r.status_code), r.text
        wait = int(r.headers.get("Retry-After", "20"))
        print(f"  rate limited, waiting {wait} s...", flush=True)
        time.sleep(wait)


def status(url: str, timeout: float) -> str:
    """Status code of a GET, or '000' if there is no answer (like curl)."""
    try:
        return str(httpx.get(url, timeout=timeout).status_code)
    except httpx.TransportError:
        return "000"


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")  # the transcription is Arabic
    for f in (SAMPLE, BIG_FILE):
        if not f.is_file():
            sys.exit(f"Missing test audio: {f}")

    base = f"http://{tf_output('app_public_ip')}:8000"
    url = f"{base}/v1/audio/transcriptions"
    gpu_id = tf_output("gpu_instance_id")
    token = auth0_token()
    results = []

    def record(name: str, expected: str, got: str, passed: bool) -> None:
        results.append((len(results) + 1, "PASS" if passed else "FAIL", name, expected, got))
        print(f"{results[-1][1]} {len(results)}. {name}", flush=True)

    # 1. API is up
    code = status(f"{base}/", timeout=10)
    record("API is up", "200", code, code == "200")

    # 2. Transcription
    code, body = send(url, token)
    try:
        text = json.loads(body).get("text", "")
    except (ValueError, AttributeError):
        text = ""
    record("Transcription", "200 + non-empty text", f"{code} {text}", code == "200" and bool(text))

    # 3. No token
    code, _ = send(url, None)
    record("No token", "401", code, code == "401")

    # 4. Bad token
    code, _ = send(url, "abc")
    record("Bad token", "401", code, code == "401")

    # 5. Not audio
    code, body = send(url, token, file=NOT_AUDIO)
    record("Not audio", "400 (or 502)", f"{code} {body}", code in ("400", "502"))

    # 6. Over 5 MB
    code, _ = send(url, token, file=BIG_FILE)
    record("Over 5 MB", "413", code, code == "413")

    # 7. Wrong model
    code, body = send(url, token, model="whisper-1")
    record("Wrong model", "400", f"{code} {body}", code == "400" and "not available" in body)

    # 8. Rate limit: with a full bucket, the request after the first RATE_LIMIT is refused.
    print("Waiting 60 s so the rate-limit bucket is full again...", flush=True)
    time.sleep(60)
    codes = [send(url, token, file=NOT_AUDIO, wait_if_limited=False)[0] for _ in range(RATE_LIMIT + 1)]
    record("Rate limit", f"{RATE_LIMIT + 1}th is 429", " ".join(codes),
           codes[-1] == "429" and codes[0] != "429")

    # 9. vLLM closed to the internet
    gpu_ip = subprocess.run(
        ["aws", "ec2", "describe-instances", "--region", REGION, "--instance-ids", gpu_id,
         "--query", "Reservations[0].Instances[0].PublicIpAddress", "--output", "text"],
        capture_output=True, text=True, check=True,
    ).stdout.strip()
    code = status(f"http://{gpu_ip}:8000/health", timeout=5)
    record("vLLM closed to the internet", "timeout (000)", code, code == "000")

    print()
    print(f"{'#':<2} {'Result':<6} {'Check':<28} {'Expected':<21} Got")
    for n, result, name, expected, got in results:
        got = " ".join(got.split())
        got = got[:90] + "..." if len(got) > 90 else got
        print(f"{n:<2} {result:<6} {name:<28} {expected:<21} {got}")

    failed = sum(1 for r in results if r[1] == "FAIL")
    if failed:
        print(f"\n{failed} of 9 checks failed.")
        sys.exit(1)
    print("\nAll 9 checks passed.")


if __name__ == "__main__":
    main()
