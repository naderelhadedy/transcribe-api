---
name: serve-model
description: Build and start the API (FastAPI + Redis) on the app instance through SSM Run Command, pointed at vLLM. Run after /deploy-model; rerun to roll out a change.
disable-model-invocation: true
---

Run it with the PowerShell tool (takes 2-5 minutes; longer on the first run, which
installs Docker):

```
pwsh -NoProfile -File scripts/serve-model.ps1
```

It deploys the code on GitHub, not local changes: if `git status` shows uncommitted or
unpushed changes under `src/` or `docker/app/`, tell the user before running.

When it finishes, report the commit deployed and the public URL it reached.

If it fails:
- "vLLM is not reachable": vLLM is not running or not healthy; run `/deploy-model`.
- "API not reachable ... from this machine": the app runs, but this machine's IP is not
  allowed by `ingress_cidr`, or a local firewall blocks port 8000.
- Otherwise explain the cause from the container logs it printed.

Next step: `/infer-model`, then `/e2e-test`.
