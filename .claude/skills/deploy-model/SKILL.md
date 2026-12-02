---
name: deploy-model
description: Build and start vLLM on the GPU instance through SSM Run Command, and wait until it is healthy. Run after /provision; rerun to roll out a change.
disable-model-invocation: true
---

Run it with the PowerShell tool in the background (`run_in_background: true`): the first
deploy takes 10-20 minutes (a ~10 GB image, ~4 GB of weights, loading onto the GPU).

```
pwsh -NoProfile -File scripts/deploy-model.ps1
```

Tell the user it has started and roughly how long it takes. When it finishes, report the
GPU found, the commit deployed, and how long vLLM took to become healthy.

It deploys the code on GitHub, not local changes: if `git status` shows uncommitted or
unpushed changes under `docker/vllm/`, tell the user before running.

If it fails, read the remote output it printed (it ends with the last vLLM logs) and
explain the likely cause. Common ones: out of GPU memory, a gated-model 401/403 (HF token
or model terms), or the disk full.

Next step: `/serve-model`.
