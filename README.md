# transcribe-api

A self-hosted Arabic speech-to-text API. It serves
[`CohereLabs/cohere-transcribe-arabic-07-2026`](https://huggingface.co/CohereLabs/cohere-transcribe-arabic-07-2026)
with vLLM on your own AWS GPU, behind a FastAPI gateway secured with Auth0.

The main goal is to **self-host the model**: the weights, the inference server and the
audio all stay on infrastructure you control. No third-party transcription API is called.

> [!IMPORTANT]
> **The deployment needs a GPU quota approval before it can run.** New AWS accounts have a
> quota of 0 vCPUs for G instances, so `terraform apply` fails until AWS raises it.
> In **Service Quotas → Amazon EC2 → Running On-Demand G and VT instances** (`L-DB2E81BA`),
> request at least **4 vCPUs** in `us-east-1` (one g5.xlarge). Approval can take from a
> few minutes to a few days.

You also need an **HCP Terraform workspace** to hold the Terraform state, with its execution
mode set to **Local**. The [runbook](docs/runbook.md#1-local-setup-once) shows how to set it up.

## Architecture

![Architecture](docs/architecture.drawio.svg)

- The **app instance** (t3.small) is the only public entry point. It validates the
  caller's Auth0 JWT and forwards the audio to vLLM over the private network.
- The **GPU instance** (g5.xlarge, NVIDIA A10G 24 GB) runs vLLM. Its port is open only to
  the app instance.
- Both instances are managed over **SSM Session Manager**: no SSH and no open admin port.
  The Hugging Face token is kept in **SSM Parameter Store** and never written to disk.

The diagram is an editable draw.io file: open `docs/architecture.drawio.svg` in
[draw.io](https://app.diagrams.net) to change it.

## Usage

The API is OpenAI-compatible: same path, form fields and error format as
OpenAI's `POST /v1/audio/transcriptions`.

```bash
curl -X POST "http://<app_public_ip>:8000/v1/audio/transcriptions" \
  -H "Authorization: Bearer $TOKEN" \
  -F "file=@sample.wav" \
  -F "model=CohereLabs/cohere-transcribe-arabic-07-2026" \
  -F "language=ar"
```

```json
{ "text": "..." }
```

| Field | Required | Notes |
| --- | --- | --- |
| `file` | Yes | Audio, at most 25 MB |
| `model` | Yes | Must be `CohereLabs/cohere-transcribe-arabic-07-2026`, the one model served |
| `language` | No | Defaults to `ar` |
| `response_format` | No | `json` (default) or `text`; other OpenAI formats work if vLLM supports them |
| `stream` | No | Only `false` for now |

Errors use OpenAI's format: `{"error": {"message", "type", "param", "code"}}`.

Each calling app (Auth0 client ID) may send 6 requests per minute: a burst of up
to 6, then 1 more every 10 seconds (a token bucket). Over that, the API answers
`429` with a `Retry-After` header (seconds until the next request is allowed).

The official OpenAI SDK works too, with only the base URL changed:

```python
from openai import OpenAI

client = OpenAI(base_url="http://<app_public_ip>:8000/v1", api_key=TOKEN)
result = client.audio.transcriptions.create(
    model="CohereLabs/cohere-transcribe-arabic-07-2026",
    file=open("sample.wav", "rb"),
    language="ar",
)
print(result.text)
```

Uploads are limited to 25 MB. Callers get `$TOKEN` from Auth0 with the client credentials
flow; see [docs/auth0.md](docs/auth0.md).

## Getting started

Follow the **[runbook](docs/runbook.md)**. It covers every step from an empty AWS account
to a real transcription, and the teardown afterwards:

1. Create the infrastructure with Terraform.
2. Build and run vLLM on the GPU instance.
3. Build and run the API on the app instance.
4. Test end to end from your laptop.
5. Destroy everything with `terraform destroy`.

While it runs, the stack costs about **$1.05/hour**, mostly the GPU instance.

### Automated commands

Each step is also a script in `scripts/`, wrapped as a Claude Code slash command. Put
`HF_TOKEN`, `AUTH0_CLIENT_ID` and `AUTH0_CLIENT_SECRET` in `.env` first, and install the
local dependencies into the repo's venv: `venv\Scripts\pip install -r requirements/dev.txt`.

| Command | Script | What it does |
| --- | --- | --- |
| `/preflight` | `preflight.ps1` | Read-only checks: tools, AWS credentials, GPU quota, HCP login, `.env`, model access, Auth0 |
| `/provision` | `provision.ps1 -Plan`, then `-Apply` | Terraform plan, your confirmation, apply; waits for SSM |
| `/deploy-model` | `deploy-model.ps1` | Builds and starts vLLM on the GPU instance over SSM Run Command |
| `/serve-model` | `serve-model.ps1` | Builds and starts the API and Redis on the app instance |
| `/infer-model` | `infer_model.py [audio]` | Transcribes a file through the API with the OpenAI SDK |
| `/e2e-test` | `e2e-test.ps1` | Runs the 9 live checks from the runbook |
| `/destroy` | `destroy.ps1 -Plan`, then `-Apply` | Destroy plan, your confirmation, destroy; checks nothing is left |

Without Claude Code, run the scripts directly, e.g. `pwsh scripts/preflight.ps1`.
Deploys use the code on GitHub, so push changes before `/deploy-model` or `/serve-model`.

## Documentation

| Document | Contents |
| --- | --- |
| [Runbook](docs/runbook.md) | Deploy, test and tear down, step by step |
| [AWS architecture](docs/aws-architecture.md) | Every AWS resource, the network rules and how the HF token travels |
| [Auth0](docs/auth0.md) | Setting up the API and onboarding callers |
| [Rate limiting](docs/rate-limiting.md) | How the per-caller limit works, and the Redis script behind it |
| [Roadmap](docs/roadmap.md) | Planned improvements |

## Repository layout

```
src/app/      FastAPI service: endpoints, Auth0 JWT validation, vLLM client
docker/app/   API image and compose file
docker/vllm/  vLLM image and compose file
terraform/    AWS infrastructure (VPC, instances, IAM, Parameter Store)
scripts/      Deploy and test scripts behind the slash commands, Auth0 token helper
docs/         Runbook, architecture and Auth0 guides
```

## Tech stack

Python · FastAPI · vLLM · Docker Compose · Terraform · AWS (EC2, VPC, IAM, SSM) · Auth0
