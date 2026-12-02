<div align="center">

# transcribe-api

**Self-hosted Arabic speech-to-text: an open-weights Cohere model on your own AWS GPU, served through vLLM behind an OpenAI-compatible API.**

[![Model](https://img.shields.io/badge/🤗_model-cohere--transcribe--arabic--07--2026-FFD21E)](https://huggingface.co/CohereLabs/cohere-transcribe-arabic-07-2026)
[![vLLM](https://img.shields.io/badge/vLLM-v0.25.1-30A2FF)](https://docs.vllm.ai/en/latest/deployment/docker/)
[![Docker image](https://img.shields.io/badge/docker-vllm%2Fvllm--openai-2496ED?logo=docker&logoColor=white)](https://hub.docker.com/layers/vllm/vllm-openai/v0.25.1/images)
[![Terraform](https://img.shields.io/badge/Terraform-HCP-844FBA?logo=terraform&logoColor=white)](terraform/)
[![AWS](https://img.shields.io/badge/AWS-g5.xlarge_·_A10G-FF9900)](docs/aws-architecture.md)
[![API](https://img.shields.io/badge/API-OpenAI--compatible-412991)](#try-it)

[Runbook](docs/runbook.md) · [Architecture](docs/aws-architecture.md) · [Auth0](docs/auth0.md) · [Rate limiting](docs/rate-limiting.md) · [Roadmap](docs/roadmap.md)

<br>

<img src="docs/request-flow.svg" alt="Animated flow: the client gets a JWT from Auth0, uploads audio to the API gateway, the gateway checks it and forwards it to vLLM on the GPU, and the text comes back" width="100%">

</div>

---

The goal of this project is to **self-host a model end to end**: the weights, the inference
engine and the audio all stay on infrastructure you control. No third-party transcription API
is called at any point.

### Before you start

- [ ] **AWS GPU quota of at least 4 vCPUs** for G instances.
- [ ] **HCP Terraform workspace** for the state, in Local execution mode.
- [ ] **Hugging Face token** whose account has accepted the model's terms.
- [ ] **Auth0** API and machine-to-machine app.

Each item is explained step by step in [runbook § 1](docs/runbook.md#1-local-setup-once).

## Why self-host?

| | Calling a hosted API | Self-hosting |
| --- | --- | --- |
| 💰 **Cost at scale** | Billed per minute of audio, so the bill grows with every request. | You pay for the GPU by the hour. Past a certain volume, that is cheaper. |
| 🔒 **Data and privacy** | Audio is sent to someone else's servers. | Audio goes from your client to your VPC and nowhere else. |
| 🎛️ **Control** | The provider picks the model version, the limits and the latency. | You pin the exact model revision, tune the engine, and own the tail latency. |

## Architecture

![Architecture](docs/architecture.drawio.svg)

- The **app instance** is the only public entry point. vLLM's port is open to the app instance only.
- Both instances are managed through **SSM Session Manager**: no SSH and no open admin port.
- The Hugging Face token is kept in **SSM Parameter Store** and never written to the image or the state.

Details on every resource are in [docs/aws-architecture.md](docs/aws-architecture.md). The diagram is
an editable draw.io file: open `docs/architecture.drawio.svg` in [draw.io](https://app.diagrams.net).

## Deployment, serving, inference

The project is split into three stages, and each one has its own command:

| Stage | What it means | Here | Command&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp; |
| --- | --- | --- | --- |
| 🚀 **Model deployment** | Getting the model running on hardware: GPU, drivers, weights, inference engine | vLLM on a g5.xlarge loads the Cohere model from Hugging Face | `/provision`<br>`/deploy-model` |
| 🌐 **Model serving** | Exposing the running model as a secure, reliable API | FastAPI gateway: Auth0 JWT, rate limit, upload limit, OpenAI-compatible routes | `/serve-model` |
| 🎯 **Model inference** | Sending real input and getting predictions back | Audio in, Arabic text out, via curl or the OpenAI SDK | `/infer-model`<br>`/e2e-test` |

## The model and the engine

<table>
<tr>
<td width="96" align="center"><img src="docs/assets/cohere.webp" alt="Cohere" width="72"></td>
<td>

**[CohereLabs/cohere-transcribe-arabic-07-2026](https://huggingface.co/CohereLabs/cohere-transcribe-arabic-07-2026)**:
an Arabic speech recognition model from Cohere Labs, covering Arabic dialects and English. It is
fine-tuned from `cohere-transcribe-03-2026` and released under Apache-2.0. Access is gated, so accept
the terms on the model page with the account behind your `HF_TOKEN`.

</td>
</tr>
</table>

vLLM runs from the official **[`vllm/vllm-openai:v0.25.1`](https://hub.docker.com/layers/vllm/vllm-openai/v0.25.1/images)**
image (CUDA 13), extended with the audio extras the model needs, following the
[vLLM Docker guide](https://docs.vllm.ai/en/latest/deployment/docker/). See
[`docker/vllm/`](docker/vllm/).

| Engine setting | Why |
| --- | --- |
| `--revision=c3e911b…` | Pins the weights and the processor code to one commit |
| `--trust-remote-code` | The audio processor ships as Python code in the model repo |
| `--dtype=bfloat16` | The model's native type; the A10G (Ampere) supports it |
| `ipc: host` | vLLM's processes share memory, and Docker's default is too small |
| `HF_TOKEN_PATH` | The token is read from a file, so it is never an environment value |

## Getting started

There are two ways to go from an empty AWS account to a real transcription. Both run the same steps.

**Option A: Claude Code commands (automated).** Copy `.env.example` to `.env` and fill in
`HF_TOKEN`, `AUTH0_CLIENT_ID` and `AUTH0_CLIENT_SECRET`. Install the local dependencies into the repo's venv with
`venv\Scripts\pip install -r requirements/dev.txt`. Then run the commands in order:

| # | Command | Script | What it does |
| --- | --- | --- | --- |
| 1 | `/preflight` | `preflight.ps1` | Read-only checks: tools, AWS credentials, GPU quota, HCP login, `.env`, model access, Auth0 |
| 2 | `/provision` | `provision.ps1 -Plan`, then `-Apply` | Terraform plan, your confirmation, then apply; waits for SSM |
| 3 | `/deploy-model` | `deploy-model.ps1` | Builds and starts vLLM on the GPU instance over SSM Run Command |
| 4 | `/serve-model` | `serve-model.ps1` | Builds and starts the API and Redis on the app instance |
| 5 | `/infer-model` | `infer_model.py [audio]` | Transcribes a file through the API with the OpenAI SDK |
| 6 | `/e2e-test` | `e2e-test.ps1` | Runs the runbook's 9 live checks |
| 7 | `/destroy` | `destroy.ps1 -Plan`, then `-Apply` | Destroy plan, your confirmation, then destroy; checks nothing is left |

Without Claude Code, run the scripts directly, e.g. `pwsh scripts/preflight.ps1`. Deploys pull the
code from GitHub, so push your changes before `/deploy-model` or `/serve-model`.

**Option B: the runbook (manual).** The **[runbook](docs/runbook.md)** walks through every command by
hand, with a check after each step, and covers the teardown.

> [!TIP]
> The stack costs about **$1.05/hour** while it runs, mostly the GPU. Run `/destroy` when you are done.

## Try it

The API mirrors OpenAI's `POST /v1/audio/transcriptions`: same path, form fields and error format.
Callers get `$TOKEN` from Auth0 with the client credentials flow, as described in [docs/auth0.md](docs/auth0.md).

**With curl**

```bash
curl -X POST "http://<app_public_ip>:8000/v1/audio/transcriptions" \
  -H "Authorization: Bearer $TOKEN" \
  -F "file=@samples/sample-below-5MB.m4a" \
  -F "model=CohereLabs/cohere-transcribe-arabic-07-2026" \
  -F "language=ar"
```

```json
{ "text": "..." }
```

**With the OpenAI SDK**: only `base_url` changes.

```python
from openai import OpenAI

client = OpenAI(base_url="http://<app_public_ip>:8000/v1", api_key=TOKEN)
result = client.audio.transcriptions.create(
    model="CohereLabs/cohere-transcribe-arabic-07-2026",
    file=open("samples/sample-below-5MB.m4a", "rb"),
    language="ar",
)
print(result.text)
```

`/infer-model` runs this SDK call for you (see [`scripts/infer_model.py`](scripts/infer_model.py)), and
`/e2e-test` runs the full set of checks with curl.

| Field | Required | Notes |
| --- | --- | --- |
| `file` | Yes | Audio, at most 5 MB |
| `model` | Yes | Must be `CohereLabs/cohere-transcribe-arabic-07-2026`, the one model served |
| `language` | No | Defaults to `ar` |
| `response_format` | No | `json` (default) or `text`; other OpenAI formats work if vLLM supports them |
| `stream` | No | Only `false` for now |

<details>
<summary><b>Errors and limits</b></summary>

- Errors use OpenAI's format: `{"error": {"message", "type", "param", "code"}}`.
- Uploads over 5 MB get `413`, before anything is sent to the GPU.
- Each calling app (Auth0 client ID) may send 6 requests per minute: a burst of up to 6, then 1 more
  every 10 seconds (a token bucket). Over that, the API answers `429` with a `Retry-After` header.
  See [docs/rate-limiting.md](docs/rate-limiting.md).

</details>

## Repository layout

```
src/app/       FastAPI gateway: endpoints, Auth0 JWT validation, rate limit, vLLM client
docker/vllm/   vLLM image (official image + audio extras) and compose file
docker/app/    API image and compose file (with Redis)
terraform/     AWS infrastructure: VPC, instances, IAM, Parameter Store
scripts/       Scripts behind the slash commands
.claude/       Claude Code slash commands (skills)
samples/       Test audio, below and above the 5 MB limit
docs/          Runbook, architecture, Auth0 and rate-limiting guides
```

## Tech stack

<p>
  <a href="https://www.python.org"><img src="https://img.shields.io/badge/Python-3776AB?style=for-the-badge&logo=python&logoColor=white" alt="Python"></a>
  <a href="https://fastapi.tiangolo.com"><img src="https://img.shields.io/badge/FastAPI-009688?style=for-the-badge&logo=fastapi&logoColor=white" alt="FastAPI"></a>
  <a href="https://docs.vllm.ai"><img src="https://img.shields.io/badge/vLLM-30A2FF?style=for-the-badge&logo=vllm&logoColor=white" alt="vLLM"></a>
  <a href="https://huggingface.co"><img src="https://img.shields.io/badge/Hugging_Face-FFD21E?style=for-the-badge&logo=huggingface&logoColor=black" alt="Hugging Face"></a>
  <a href="https://www.docker.com"><img src="https://img.shields.io/badge/Docker-2496ED?style=for-the-badge&logo=docker&logoColor=white" alt="Docker"></a>
  <a href="https://developer.hashicorp.com/terraform"><img src="https://img.shields.io/badge/Terraform-844FBA?style=for-the-badge&logo=terraform&logoColor=white" alt="Terraform"></a>
  <a href="https://aws.amazon.com"><img src="https://img.shields.io/badge/AWS-232F3E?style=for-the-badge&logo=data:image/svg%2bxml;base64,PHN2ZyByb2xlPSJpbWciIHZpZXdCb3g9IjAgMCAyNCAyNCIgeG1sbnM9Imh0dHA6Ly93d3cudzMub3JnLzIwMDAvc3ZnIj48dGl0bGU+QW1hem9uIFdlYiBTZXJ2aWNlczwvdGl0bGU+PHBhdGggZmlsbD0id2hpdGUiIGQ9Ik02Ljc2MyAxMC4wMzZjMCAuMjk2LjAzMi41MzUuMDg4LjcxLjA2NC4xNzYuMTQ0LjM2OC4yNTYuNTc2LjA0LjA2My4wNTYuMTI3LjA1Ni4xODMgMCAuMDgtLjA0OC4xNi0uMTUyLjI0bC0uNTAzLjMzNWEuMzgzLjM4MyAwIDAgMS0uMjA4LjA3MmMtLjA4IDAtLjE2LS4wNC0uMjM5LS4xMTJhMi40NyAyLjQ3IDAgMCAxLS4yODctLjM3NSA2LjE4IDYuMTggMCAwIDEtLjI0OC0uNDcxYy0uNjIyLjczNC0xLjQwNSAxLjEwMS0yLjM0NyAxLjEwMS0uNjcgMC0xLjIwNS0uMTkxLTEuNTk2LS41NzQtLjM5MS0uMzg0LS41OS0uODk0LS41OS0xLjUzMyAwLS42NzguMjM5LTEuMjMuNzI2LTEuNjQ0LjQ4Ny0uNDE1IDEuMTMzLS42MjMgMS45NTUtLjYyMy4yNzIgMCAuNTUxLjAyNC44NDYuMDY0LjI5Ni4wNC42LjEwNC45MTguMTc2di0uNTgzYzAtLjYwNy0uMTI3LTEuMDMtLjM3NS0xLjI3Ny0uMjU1LS4yNDgtLjY4Ni0uMzY3LTEuMy0uMzY3LS4yOCAwLS41NjguMDMxLS44NjMuMTAzLS4yOTUuMDcyLS41ODMuMTYtLjg2Mi4yNzJhMi4yODcgMi4yODcgMCAwIDEtLjI4LjEwNC40ODguNDg4IDAgMCAxLS4xMjcuMDIzYy0uMTEyIDAtLjE2OC0uMDgtLjE2OC0uMjQ3di0uMzkxYzAtLjEyOC4wMTYtLjIyNC4wNTYtLjI4YS41OTcuNTk3IDAgMCAxIC4yMjQtLjE2N2MuMjc5LS4xNDQuNjE0LS4yNjQgMS4wMDUtLjM2YTQuODQgNC44NCAwIDAgMSAxLjI0Ni0uMTUxYy45NSAwIDEuNjQ0LjIxNiAyLjA5MS42NDcuNDM5LjQzLjY2MiAxLjA4NS42NjIgMS45NjN2Mi41ODZ6bS0zLjI0IDEuMjE0Yy4yNjMgMCAuNTM0LS4wNDguODIyLS4xNDQuMjg3LS4wOTYuNTQzLS4yNzEuNzU4LS41MS4xMjgtLjE1Mi4yMjQtLjMyLjI3Mi0uNTEyLjA0Ny0uMTkxLjA4LS40MjMuMDgtLjY5NHYtLjMzNWE2LjY2IDYuNjYgMCAwIDAtLjczNS0uMTM2IDYuMDIgNi4wMiAwIDAgMC0uNzUtLjA0OGMtLjUzNSAwLS45MjYuMTA0LTEuMTkuMzItLjI2My4yMTUtLjM5LjUxOC0uMzkuOTE3IDAgLjM3NS4wOTUuNjU1LjI5NS44NDYuMTkxLjIuNDcuMjk2LjgzOC4yOTZ6bTYuNDEuODYyYy0uMTQ0IDAtLjI0LS4wMjQtLjMwNC0uMDgtLjA2NC0uMDQ4LS4xMi0uMTYtLjE2OC0uMzExTDcuNTg2IDUuNTVhMS4zOTggMS4zOTggMCAwIDEtLjA3Mi0uMzJjMC0uMTI4LjA2NC0uMi4xOTEtLjJoLjc4M2MuMTUxIDAgLjI1NS4wMjUuMzEuMDguMDY1LjA0OC4xMTMuMTYuMTYuMzEybDEuMzQyIDUuMjg0IDEuMjQ1LTUuMjg0Yy4wNC0uMTYuMDg4LS4yNjQuMTUxLS4zMTJhLjU0OS41NDkgMCAwIDEgLjMyLS4wOGguNjM4Yy4xNTIgMCAuMjU2LjAyNS4zMi4wOC4wNjMuMDQ4LjEyLjE2LjE1MS4zMTJsMS4yNjEgNS4zNDggMS4zODEtNS4zNDhjLjA0OC0uMTYuMTA0LS4yNjQuMTYtLjMxMmEuNTIuNTIgMCAwIDEgLjMxMS0uMDhoLjc0M2MuMTI3IDAgLjIuMDY1LjIuMiAwIC4wNC0uMDA5LjA4LS4wMTcuMTI4YTEuMTM3IDEuMTM3IDAgMCAxLS4wNTYuMmwtMS45MjMgNi4xN2MtLjA0OC4xNi0uMTA0LjI2My0uMTY4LjMxMWEuNTEuNTEgMCAwIDEtLjMwMy4wOGgtLjY4N2MtLjE1MSAwLS4yNTUtLjAyNC0uMzItLjA4LS4wNjMtLjA1Ni0uMTE5LS4xNi0uMTUtLjMybC0xLjIzOC01LjE0OC0xLjIzIDUuMTRjLS4wNC4xNi0uMDg3LjI2NC0uMTUuMzItLjA2NS4wNTYtLjE3Ny4wOC0uMzIuMDh6bTEwLjI1Ni4yMTVjLS40MTUgMC0uODMtLjA0OC0xLjIyOS0uMTQzLS4zOTktLjA5Ni0uNzEtLjItLjkxOC0uMzItLjEyOC0uMDcxLS4yMTUtLjE1MS0uMjQ3LS4yMjNhLjU2My41NjMgMCAwIDEtLjA0OC0uMjI0di0uNDA3YzAtLjE2Ny4wNjQtLjI0Ny4xODMtLjI0Ny4wNDggMCAuMDk2LjAwOC4xNDQuMDI0LjA0OC4wMTYuMTIuMDQ4LjIuMDguMjcxLjEyLjU2Ni4yMTUuODc4LjI3OS4zMTkuMDY0LjYzLjA5Ni45NS4wOTYuNTAyIDAgLjg5NC0uMDg4IDEuMTY1LS4yNjRhLjg2Ljg2IDAgMCAwIC40MTUtLjc1OC43NzcuNzc3IDAgMCAwLS4yMTUtLjU1OWMtLjE0NC0uMTUxLS40MTYtLjI4Ny0uODA3LS40MTVsLTEuMTU3LS4zNmMtLjU4My0uMTgzLTEuMDE0LS40NTQtMS4yNzctLjgxM2ExLjkwMiAxLjkwMiAwIDAgMS0uNC0xLjE1OGMwLS4zMzUuMDczLS42My4yMTYtLjg4Ni4xNDQtLjI1NS4zMzUtLjQ3OS41NzUtLjY1NC4yNC0uMTg0LjUxLS4zMi44My0uNDE1LjMyLS4wOTYuNjU1LS4xMzYgMS4wMDYtLjEzNi4xNzUgMCAuMzU5LjAwOC41MzUuMDMyLjE4My4wMjQuMzUuMDU2LjUxOC4wODguMTYuMDQuMzEyLjA4LjQ1NS4xMjcuMTQ0LjA0OC4yNTYuMDk2LjMzNi4xNDRhLjY5LjY5IDAgMCAxIC4yNC4yLjQzLjQzIDAgMCAxIC4wNzEuMjYzdi4zNzVjMCAuMTY4LS4wNjQuMjU2LS4xODQuMjU2YS44My44MyAwIDAgMS0uMzAzLS4wOTYgMy42NTIgMy42NTIgMCAwIDAtMS41MzItLjMxMWMtLjQ1NSAwLS44MTUuMDcxLTEuMDYyLjIyMy0uMjQ4LjE1Mi0uMzc1LjM4My0uMzc1LjcxIDAgLjIyNC4wOC40MTYuMjQuNTY3LjE1OS4xNTIuNDU0LjMwNC44NzcuNDRsMS4xMzQuMzU4Yy41NzQuMTg0Ljk5LjQ0IDEuMjM3Ljc2Ny4yNDcuMzI3LjM2Ny43MDIuMzY3IDEuMTE3IDAgLjM0My0uMDcyLjY1NS0uMjA3LjkyNi0uMTQ0LjI3Mi0uMzM2LjUxMS0uNTgzLjcwMy0uMjQ4LjItLjU0My4zNDMtLjg4Ni40NDctLjM2LjExMS0uNzM0LjE2Ny0xLjE0Mi4xNjd6TTIxLjY5OCAxNi4yMDdjLTIuNjI2IDEuOTQtNi40NDIgMi45NjktOS43MjIgMi45NjktNC41OTggMC04Ljc0LTEuNy0xMS44Ny00LjUyNi0uMjQ3LS4yMjMtLjAyNC0uNTI3LjI3Mi0uMzUxIDMuMzg0IDEuOTYzIDcuNTU5IDMuMTUzIDExLjg3NyAzLjE1MyAyLjkxNCAwIDYuMTE0LS42MDcgOS4wNi0xLjg1Mi40MzktLjIuODE0LjI4Ny4zODMuNjA3ek0yMi43OTIgMTQuOTYxYy0uMzM2LS40My0yLjIyLS4yMDctMy4wNzQtLjEwMy0uMjU1LjAzMi0uMjk1LS4xOTItLjA2My0uMzYgMS41LTEuMDUzIDMuOTY3LS43NSA0LjI1NC0uMzk5LjI4Ny4zNi0uMDggMi44MjYtMS40ODUgNC4wMDctLjIxNS4xODQtLjQyMy4wODgtLjMyNy0uMTUxLjMyLS43OSAxLjAzLTIuNTcuNjk1LTIuOTk0eiIvPjwvc3ZnPg==&logoColor=white" alt="AWS"></a>
  <a href="https://www.nvidia.com/en-us/data-center/products/a10-gpu/"><img src="https://img.shields.io/badge/NVIDIA_A10G-76B900?style=for-the-badge&logo=nvidia&logoColor=white" alt="NVIDIA A10G"></a>
  <a href="https://auth0.com"><img src="https://img.shields.io/badge/Auth0-EB5424?style=for-the-badge&logo=auth0&logoColor=white" alt="Auth0"></a>
  <a href="https://redis.io"><img src="https://img.shields.io/badge/Redis-FF4438?style=for-the-badge&logo=redis&logoColor=white" alt="Redis"></a>
</p>
