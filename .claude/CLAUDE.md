# CLAUDE.md

Behavioral guidelines to reduce common LLM coding mistakes. Merge with project-specific instructions as needed.

**Tradeoff:** These guidelines bias toward caution over speed. For trivial tasks, use judgment.

## 1. Think Before Coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**

Before implementing:
- State your assumptions explicitly. If uncertain, ask.
- If multiple interpretations exist, present them - don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask.

## 2. Simplicity First

**Minimum code that solves the problem. Nothing speculative.**

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" that wasn't requested.
- No error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.

Ask yourself: "Would a senior engineer say this is overcomplicated?" If yes, simplify.

## 3. Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing code:
- Don't "improve" adjacent code, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- If you notice unrelated dead code, mention it - don't delete it.

When your changes create orphans:
- Remove imports/variables/functions that YOUR changes made unused.
- Don't remove pre-existing dead code unless asked.

The test: Every changed line should trace directly to the user's request.

## 4. Goal-Driven Execution

**Define success criteria. Loop until verified.**

Transform tasks into verifiable goals:
- "Add validation" → "Write tests for invalid inputs, then make them pass"
- "Fix the bug" → "Write a test that reproduces it, then make it pass"
- "Refactor X" → "Ensure tests pass before and after"

For multi-step tasks, state a brief plan:
```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
3. [Step] → verify: [check]
```

Strong success criteria let you loop independently. Weak criteria ("make it work") require constant clarification.

---

**These guidelines are working if:** fewer unnecessary changes in diffs, fewer rewrites due to overcomplication, and clarifying questions come before implementation rather than after mistakes.

## This project

Self-hosted Arabic speech-to-text: `CohereLabs/cohere-transcribe-arabic-07-2026` served by vLLM
v0.25.1 on a g5.xlarge (A10G) in AWS us-east-1, behind a FastAPI gateway (Auth0 JWT, Redis rate
limit, 5 MB upload limit) on a t3.small. Terraform state lives in HCP Terraform (workspace
`transcribe-api`, Local execution). Details: `docs/aws-architecture.md`, `docs/runbook.md`.

### Rules
- Never run `terraform apply` or `destroy`, or anything else that creates billed resources, unless
  the user says so in this conversation. Show the plan first, and apply only after the user's yes.
- Work in small steps and explain each one. Commit on `main` only, never on a new branch.
  Commit and push only when asked; commit messages are `type: description`.
- Never read, print or commit `.env`. The HF token reaches Terraform only as `TF_VAR_hf_token`
  and the GPU instance only through Parameter Store.

### How things run
- Tests: `venv\Scripts\python -m pytest -q` (offline: fake Auth0 keys, fakeredis, fake vLLM).
  A hook runs them after edits to `src/` or `tests/`; CI runs them and `terraform validate`.
- Deploys clone or pull the repo from GitHub on the instance, so **push before deploying**
  (`docs/runbook.md`, steps 3 and 4), or the old code is deployed.
- `scripts/` holds the scripts behind `/call-transcribe-api` and `/run-e2e-tests`;
  `scripts/call_transcribe_api.py` holds their shared values (model name, Auth0 token
  request) and `run_e2e_tests.py` imports them.

### Keep these in sync when they change
- **Model name**: `src/app/config.py`, `docker/vllm/compose.yaml` and `Dockerfile`,
  `scripts/call_transcribe_api.py`, README and docs.
- **Rate limit** (3/min) and **upload limit** (5 MB): `src/app/config.py` / `endpoints.py`, tests,
  `scripts/run_e2e_tests.py`, README, `docs/rate-limiting.md`, `docs/runbook.md`.
- **Auth0 domain and audience**: `src/app/config.py`, `scripts/` (token requests), `docs/auth0.md`.
- **vLLM version**: `docker/vllm/Dockerfile` and README.
