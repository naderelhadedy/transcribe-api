---
name: preflight
description: Read-only checks before deploying transcribe-api to AWS (tools, AWS credentials, GPU quota, HCP login, .env secrets, HF model access, Auth0 credentials, public repo). Costs nothing.
disable-model-invocation: true
---

Run the checks with the PowerShell tool:

```
pwsh -NoProfile -File scripts/preflight.ps1
```

Then report the results table to the user. For each FAIL, give the fix in one line, using
"1. Local setup" in `docs/runbook.md` (for example: the quota request path, the Session
Manager plugin installer, `terraform login`, accepting the model's terms on Hugging Face).
A WARN does not block deploying.

If everything required passes, the next step is `/provision`.

Never print or read the contents of `.env`; the script only reports whether each key is set.
