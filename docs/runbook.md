# Runbook

Every step to bring the stack up on AWS, build and run both services on their instances,
run a real transcription through the API, and tear everything down again.

```
Laptop ── terraform apply ──► AWS (VPC, 2 instances, Parameter Store)
Laptop ── SSM session ──────► GPU instance: clone repo, fetch HF token, build and run vLLM
Laptop ── SSM session ──────► App instance: clone repo, build and run the API
Laptop ── Auth0 token + POST /v1/audio/transcriptions ──► App ──► vLLM ──► text
Laptop ── terraform destroy
```

Both images are built on the instance that runs them, from a public clone of the repo.
No registry is involved. ECR comes later, with GitHub Actions (see
[aws-architecture.md](aws-architecture.md)).

Laptop commands are for **PowerShell** on Windows. Commands inside an SSM session run on
the instance, not in PowerShell: `aws ssm start-session` opens a remote terminal, and
PowerShell only passes your keystrokes through. Both instances run Ubuntu. A session
starts as `ssm-user` in `sh`; the first command, `sudo -i`, switches to root's login
shell, which is **bash**. Every command after it in this runbook is bash.

Two PowerShell rules used throughout:

- Call **`curl.exe`**, not `curl`. In Windows PowerShell 5.1, `curl` is an alias for
  `Invoke-WebRequest`, which takes different options.
- Write **`${APP_IP}:8000`**, not `$APP_IP:8000`. PowerShell reads `$name:...` as a
  scoped variable (like `$env:PATH`), so the braces are needed before a colon.

> **Automated:** the end-to-end checks in step 5 are also the Claude Code skills
> `/call-transcribe-api` and `/run-e2e-tests` (see the README).

> **Cost while it runs:** about **$1.05/hour** in total (g5.xlarge ≈ $1.01, t3.small ≈ $0.02,
> two public IPv4 addresses, disks). Destroy as soon as you are done (step 6).

---

## 1. Local setup (once)

| Tool | Why | Check | Status on this machine |
| --- | --- | --- | --- |
| AWS CLI v2 | Terraform credentials, SSM sessions | `aws --version` | Installed (2.42.3) |
| **Session Manager plugin** | Needed by `aws ssm start-session` | `session-manager-plugin --version` | **Missing**: install from [AWS](https://s3.amazonaws.com/session-manager-downloads/plugin/latest/windows/SessionManagerPluginSetup.exe), then open a new terminal |
| Terraform ~> 1.15 | Create and destroy the infrastructure | `terraform -version` | Installed (1.15.2) |
| PowerShell, curl.exe | Commands in this runbook | `curl.exe --version` | Installed (curl.exe ships with Windows) |

Docker is **not** needed locally for this test: the images are built on the instances.

Accounts and access:

- **AWS GPU quota (request this first).** New AWS accounts have a quota of 0 vCPUs for
  G instances, so `terraform apply` fails until AWS raises it.
  1. Open **Service Quotas → Amazon EC2 → Running On-Demand G and VT instances**
     (quota code `L-DB2E81BA`) in `us-east-1`.
  2. Request at least **4 vCPUs**, enough for one g5.xlarge.
  3. Wait for approval. It can take from a few minutes to a few days. Check the current value with
     `aws service-quotas get-service-quota --region us-east-1 --service-code ec2 --quota-code L-DB2E81BA --query Quota.Value`.
- **AWS credentials** (`aws configure` or a profile) that can create VPC, EC2, IAM and SSM
  resources in `us-east-1`. Check with `aws sts get-caller-identity`.
- **HCP Terraform workspace** for the Terraform state (free tier is enough). Plan and apply
  still run on your laptop; HCP only stores the state.
  1. At [app.terraform.io](https://app.terraform.io), create an organization and, inside it,
     a **CLI-driven** workspace named `transcribe-api`.
  2. In the workspace's **Settings → General**, set **Execution Mode** to **Local**. With the
     default (Remote), plan and apply run on HCP's servers, which have no AWS credentials.
  3. If your organization is not `nader-elhadedy-workspace`, change `organization` in
     `terraform/versions.tf` to its name.
  4. Run `terraform login` once and paste the token it asks for.
- **Hugging Face:** the account behind your token has accepted the model's terms on
  [its page](https://huggingface.co/CohereLabs/cohere-transcribe-arabic-07-2026) (the model is gated).
- **Auth0:** the API and one M2M test app exist, as in [auth0.md](auth0.md). You need that app's
  client ID and client secret.
- **Repo access for the instances**, one of:
  - **Public repo:** the instances clone it without credentials. Before switching it, check
    the **whole git history** for secrets (`.env`, client secrets, tokens), not just the
    current files.
  - **Private repo + token:** create a GitHub **fine-grained personal access token**
    (Settings → Developer settings → Personal access tokens → Fine-grained tokens) with
    repository access **only** to `transcribe-api`, permission **Contents: Read-only**, and a
    short expiration (for example 7 days). Type it when `git clone` asks for a password
    (steps 3 and 4).

---

## 2. Create the infrastructure

```powershell
cd terraform
# Read HF_TOKEN from the repo's .env; never echo it
$env:TF_VAR_hf_token = (Get-Content ..\.env | Where-Object { $_ -like 'HF_TOKEN=*' } | Select-Object -First 1) -replace '^HF_TOKEN=', ''

terraform init
terraform plan      # review: everything is "to add", nothing to change or destroy
terraform apply     # type "yes"
```

To type the token instead of reading it from `.env`, replace the `$env:TF_VAR_hf_token` line
with this one (it masks the input; needs PowerShell 7):

```powershell
$env:TF_VAR_hf_token = Read-Host "Hugging Face token" -MaskInput
```

Don't put the token in a command such as `$env:TF_VAR_hf_token = "hf_..."` or
`-var "hf_token=hf_..."`: PowerShell saves typed commands to a plain-text history file.
Text typed into `Read-Host` is not saved there.

Save the outputs for the next steps:

```powershell
$APP_IP = terraform output -raw app_public_ip
$GPU_IP = terraform output -raw gpu_private_ip
$APP_ID = terraform output -raw app_instance_id
$GPU_ID = terraform output -raw gpu_instance_id
"$APP_IP $GPU_IP $APP_ID $GPU_ID"
cd ..
```

Wait a minute or two for both instances to register with SSM. Both should show `Online`:

```powershell
aws ssm describe-instance-information --region us-east-1 `
  --query "InstanceInformationList[].[InstanceId,PingStatus]" --output table
```

---

## 3. Deploy vLLM (GPU instance)

```powershell
aws ssm start-session --region us-east-1 --target $GPU_ID
```

Inside the session (bash after `sudo -i`):

```bash
sudo -i                                   # sessions start as ssm-user
nvidia-smi                                # should list one NVIDIA A10G
docker compose version || echo "Compose plugin missing: apt-get install -y docker-compose-plugin"
which aws aws2                            # the AWS CLI is preinstalled; note its name

git clone https://github.com/naderelhadedy/transcribe-api.git /opt/transcribe-api
cd /opt/transcribe-api/docker/vllm
```

If the repo is private, `git clone` asks for credentials. Enter your GitHub username, then
paste the token as the password (nothing shows while you type). Git doesn't save it, since
no credential helper is set up, so `git pull` asks again. Don't put the token in the URL
(`https://<token>@github.com/...`): git stores that URL in `.git/config` and bash keeps it
in its history.

Fetch the HF token into memory (`/run` is tmpfs), then build and start vLLM:

```bash
install -d -m 700 /run/secrets
aws ssm get-parameter --region us-east-1 --name /transcribe-api/hf-token \
  --with-decryption --query Parameter.Value --output text > /run/secrets/hf_token
chmod 400 /run/secrets/hf_token

docker compose up -d --build              # first run: ~10 GB image pull + build
docker compose logs -f                    # wait for the weights to load; Ctrl+C to stop following
```

The first start takes several minutes: it pulls the base image, installs the audio extras,
downloads about 4 GB of weights, and loads them onto the GPU. Then check it:

```bash
curl -s localhost:8000/health && echo OK
docker compose exec vllm nvidia-smi       # the container sees the A10G

# Transcribe the model's own sample, straight against vLLM
curl -sL -H "Authorization: Bearer $(cat /run/secrets/hf_token)" -o /tmp/sample1.wav \
  https://huggingface.co/CohereLabs/cohere-transcribe-arabic-07-2026/resolve/main/examples/sample1.wav
curl -s http://localhost:8000/v1/audio/transcriptions \
  -F file=@/tmp/sample1.wav \
  -F model=CohereLabs/cohere-transcribe-arabic-07-2026 \
  -F language=ar
```

The last command should print `{"text": "..."}` in Arabic. Type `exit` twice to leave.

---

## 4. Deploy the API (app instance)

```powershell
aws ssm start-session --region us-east-1 --target $APP_ID
```

Inside the session (bash after `sudo -i`):

```bash
sudo -i
apt-get update && apt-get install -y docker.io docker-compose-v2 git   # Docker is not on plain Ubuntu

GPU_IP=<value of gpu_private_ip>

# The app instance can reach vLLM over the private network
curl -s "http://$GPU_IP:8000/health" && echo "vLLM reachable"

git clone https://github.com/naderelhadedy/transcribe-api.git /opt/transcribe-api   # private repo: username + token, as in step 3
cd /opt/transcribe-api/docker/app
```

`compose.yaml` starts two containers: the API and Redis, which holds the rate-limit
counters. It requires `VLLM_URL`. Put it in a `.env` file next to it, so every later
`docker compose` command picks it up (git and `.dockerignore` both ignore this file):

```bash
echo "VLLM_URL=http://$GPU_IP:8000" > .env

docker compose up -d --build
docker compose logs --tail 20
curl -s localhost:8000/                   # {"message":"Service is working"}
```

Type `exit` twice to leave.

To deploy a code change later: `cd /opt/transcribe-api && git pull`, then
`docker compose up -d --build` in `docker/app` (or `docker/vllm`).

---

## 5. Test end to end (laptop)

Run this from **PowerShell on your laptop**, not from an SSM session. The request then
takes the same path as a real caller: over the internet to the app instance's public IP
on port 8000 (through its security group), then over the private network to vLLM.
Calling `localhost:8000` from an SSM session on the app instance skips that path; use it
only to debug.

If this is a new terminal, set the app's address again:

```powershell
$APP_IP = terraform -chdir=terraform output -raw app_public_ip
```

### Get an Auth0 access token

Either paste a token you already have (masked, and kept out of the PowerShell history):

```powershell
$TOKEN = Read-Host "Auth0 access token" -MaskInput     # starts with eyJ
```

You can get one from the script in the repo: fill in `CLIENT_ID` and `CLIENT_SECRET` at
the top of `scripts/acquire_token.py`, run `python scripts/acquire_token.py`, and copy the
printed access token (see [auth0.md](auth0.md)). Blank those values again afterwards and
never commit them.

Or request a new one directly in PowerShell with the M2M app's client ID and secret:

```powershell
$AUTH0_CLIENT_ID = Read-Host "Auth0 client ID"
$secret = Read-Host "Auth0 client secret" -AsSecureString

$body = @{
  client_id     = $AUTH0_CLIENT_ID
  client_secret = [System.Net.NetworkCredential]::new('', $secret).Password
  audience      = 'https://transcribe-api'
  grant_type    = 'client_credentials'
} | ConvertTo-Json

$TOKEN = (Invoke-RestMethod -Method Post -Uri https://dev-de5a0qyozcpgq4s1.us.auth0.com/oauth/token `
  -ContentType 'application/json' -Body $body).access_token
Remove-Variable body, secret
$TOKEN.Substring(0, 20) + '...'           # should start with eyJ
```

Don't paste tokens into a command such as `$TOKEN = "eyJ..."`: PowerShell saves typed
commands to a plain-text history file. Text typed into `Read-Host` is not saved there.

### Transcribe

The test audio is in `samples/`: `sample-below-5MB.m4a` to transcribe, and
`sample-above-5MB.m4a` for the size-limit check. Run these from the repo root.

```powershell
curl.exe -s "http://${APP_IP}:8000/v1/audio/transcriptions" `
  -H "Authorization: Bearer $TOKEN" `
  -F "file=@samples/sample-below-5MB.m4a" `
  -F "model=CohereLabs/cohere-transcribe-arabic-07-2026" `
  -F "language=ar" `
  -o result.json
code result.json                   # or: notepad result.json
```

Expected: `{"text":"<string>","usage":{"type":"duration","seconds":<int>}}` (`seconds` is the
audio's length). Errors come back as
`{"error":{"message":"...","type":"...","param":...,"code":null}}`.

To see the HTTP status code too, add `-w "\nHTTP %{http_code}\n"`. If the call fails:

| Status | Meaning |
| --- | --- |
| `401` | Token missing, expired, or for another audience (it must be `https://transcribe-api`) |
| `403` | The M2M app lacks `transcribe:access` ([auth0.md](auth0.md)) |
| `502` | The app can't reach vLLM: check `docker compose logs` on both instances |
| `429` | Over the rate limit (3 requests per minute per M2M app, 1 more every 20 s): wait the seconds in `Retry-After` |
| `504` | Audio longer than the 300-second limit |

### More checks

| # | Check | Command | Expected |
| --- | --- | --- | --- |
| 1 | API is up | `curl.exe -s "http://${APP_IP}:8000/"` | `200` `{"message":"Service is working"}` |
| 2 | Transcription | `curl.exe -s "http://${APP_IP}:8000/v1/audio/transcriptions" -H "Authorization: Bearer $TOKEN" -F file=@samples/sample-below-5MB.m4a -F model=CohereLabs/cohere-transcribe-arabic-07-2026 -F language=ar` | `200` `{"text":"..."}` |
| 3 | No token | `curl.exe -s -o NUL -w "%{http_code}\n" "http://${APP_IP}:8000/v1/audio/transcriptions" -F file=@samples/sample-below-5MB.m4a -F model=CohereLabs/cohere-transcribe-arabic-07-2026` | `401` |
| 4 | Bad token | same as 2 with `-H "Authorization: Bearer abc"` | `401` |
| 5 | Not audio | same as 2 with `-F file=@README.md` | `400` with vLLM's message (`502` if vLLM fails on it internally instead) |
| 6 | Over 5 MB | same as 2 with `-F file=@samples/sample-above-5MB.m4a` | `413` |
| 7 | Wrong model | same as 2 with `-F model=whisper-1` | `400` `Model 'whisper-1' is not available...` (checks 2, 5, 6 and 7 each use a rate-limit token: on a `429`, wait the `Retry-After` seconds and rerun) |
| 8 | Rate limit | `1..4 \| ForEach-Object { curl.exe -s -o NUL -w "%{http_code} " "http://${APP_IP}:8000/v1/audio/transcriptions" -H "Authorization: Bearer $TOKEN" -F file=@README.md -F model=CohereLabs/cohere-transcribe-arabic-07-2026 }` (`README.md` fails fast as audio, but still counts) | The 4th is `429` (wait a minute after other tests, so the bucket is full again) |
| 9 | vLLM closed to the internet | `$GPU_PUBLIC_IP = aws ec2 describe-instances --region us-east-1 --instance-ids $GPU_ID --query "Reservations[0].Instances[0].PublicIpAddress" --output text`, then `curl.exe -s -m 5 "http://${GPU_PUBLIC_IP}:8000/health"` | Times out: the GPU security group only allows the app instance |

---

## 6. Tear down

```powershell
cd terraform
$env:TF_VAR_hf_token = (Get-Content ..\.env | Where-Object { $_ -like 'HF_TOKEN=*' } | Select-Object -First 1) -replace '^HF_TOKEN=', ''
# or type it: $env:TF_VAR_hf_token = Read-Host "Hugging Face token" -MaskInput
terraform destroy     # type "yes"
cd ..

Remove-Item Env:TF_VAR_hf_token
```

`terraform destroy` removes the instances, their disks (with the cloned repo, the built images
and the HF token copy in memory), the Parameter Store token, the IAM roles and the network.
Confirm in the AWS console (EC2, region `us-east-1`) that nothing is left running.
