# Deploy the API (FastAPI + Redis) on the app instance with SSM Run Command:
# install Docker on first run, check vLLM is reachable, clone or pull the repo,
# write VLLM_URL to docker/app/.env, build and start, then wait for the API.
# Usage: pwsh scripts/serve-model.ps1

. "$PSScriptRoot\common.ps1"
$appId = Get-TfOutput 'app_instance_id'
$gpuIp = Get-TfOutput 'gpu_private_ip'

# Runs as root under /bin/sh on the instance, so plain POSIX sh.
$remote = @(
    'set -eu'
    'export HOME=/root DEBIAN_FRONTEND=noninteractive'
    # Docker is not on plain Ubuntu; wait for any boot-time apt run to release its lock
    'if ! command -v docker >/dev/null; then apt-get -o DPkg::Lock::Timeout=600 update -q && apt-get -o DPkg::Lock::Timeout=600 install -y -q docker.io docker-compose-v2 git; fi'
    "curl -sf -m 10 http://${gpuIp}:8000/health >/dev/null || { echo 'vLLM is not reachable at ${gpuIp}:8000: run /deploy-model first'; exit 1; }"
    "if [ -d /opt/transcribe-api/.git ]; then git -C /opt/transcribe-api pull --ff-only; else git clone $RepoUrl /opt/transcribe-api; fi"
    'git -C /opt/transcribe-api log --oneline -1'
    'cd /opt/transcribe-api/docker/app'
    "echo 'VLLM_URL=http://${gpuIp}:8000' > .env"
    'docker compose up -d --build --quiet-pull 2>&1 | tail -n 5'
    'i=0; while [ $i -lt 30 ]; do if curl -sf localhost:8000/ >/dev/null; then echo "API is up"; docker compose ps; exit 0; fi; i=$((i+1)); sleep 2; done'
    'echo "API did not start. Last logs:"; docker compose logs --tail 40; exit 1'
)

Invoke-RemoteScript -InstanceId $appId -Lines $remote -TimeoutSec 1800 -Comment 'serve-model'

# Same path as a real caller: over the internet to the public IP.
$appIp = Get-TfOutput 'app_public_ip'
$resp = curl.exe -s -m 10 "http://${appIp}:8000/"
if ($LASTEXITCODE -ne 0) { throw "API not reachable at http://${appIp}:8000/ from this machine (check ingress_cidr)" }
Write-Host "http://${appIp}:8000/ -> $resp"
Write-Host 'Next: /infer-model, then /e2e-test'
