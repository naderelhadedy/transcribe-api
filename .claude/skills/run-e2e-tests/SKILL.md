---
name: run-e2e-tests
description: Run the runbook's 9 live checks against the deployed API (status, transcription, auth, bad input, size limit, wrong model, rate limit, vLLM closed to the internet) and report pass/fail.
disable-model-invocation: true
---

Run it with the repo's venv Python (`venv\Scripts\python.exe` on Windows, `venv/bin/python`
elsewhere), 2-3 minutes; it waits for rate-limit tokens between checks, and 60 s before
the rate-limit check:

```
venv\Scripts\python.exe scripts/run_e2e_tests.py
```

Show the results table. For each FAIL, explain the likely cause using the status-code
table in "5. Test end to end" of `docs/runbook.md`. For example, check 8 failing with no
429 means the rate limit is off or Redis is down, and check 9 failing means the GPU's port
8000 is reachable from the internet, so tell the user that one is a security issue.

Don't fix code or infrastructure without asking.
