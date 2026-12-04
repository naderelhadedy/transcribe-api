---
name: call-transcribe-api
description: Transcribe one audio file through the deployed API with the OpenAI Python SDK (samples/sample-below-5MB.m4a by default). Optional argument - a path to an audio file.
disable-model-invocation: true
---

Run with the PowerShell tool, passing the user's file if they gave one ($ARGUMENTS). Use
the repo's venv Python (`venv\Scripts\python.exe`) if it exists, else `python`. Set
`PYTHONUTF8=1`, or printing the Arabic text fails with `UnicodeEncodeError` (cp1252 console):

```
$env:PYTHONUTF8 = '1'; venv\Scripts\python.exe scripts/call_transcribe_api.py $ARGUMENTS
```

If `openai` is missing, ask the user before installing the dev requirements into the venv
(`venv\Scripts\pip install -r requirements/dev.txt`). Never install into the global Python.

Show the transcription text. Errors come back from the SDK with the HTTP status:
- 401: Auth0 token rejected (wrong audience, or credentials in `.env` are for another app)
- 403: the M2M app lacks `transcribe:access` (`docs/auth0.md`)
- 429: rate limit (3 per minute per caller); wait the seconds in `Retry-After` and retry
- 502 or 504: the app cannot reach vLLM, or the audio is longer than 300 s

Never print the Auth0 token or the contents of `.env`.
