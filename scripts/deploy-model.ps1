# Deploy vLLM on the GPU instance with SSM Run Command (no interactive session):
# clone or pull the repo, fetch the HF token into memory, build and start the container,
# then wait for vLLM's /health. The first run takes 10-20 minutes (image + weights).
# Usage: pwsh scripts/deploy-model.ps1

. "$PSScriptRoot\common.ps1"
$gpuId = Get-TfOutput 'gpu_instance_id'

# Runs as root under /bin/sh on the instance, so plain POSIX sh.
$remote = @(
    'set -eu'
    'export HOME=/root'
    'nvidia-smi --query-gpu=name,memory.total --format=csv,noheader'
    "if [ -d /opt/transcribe-api/.git ]; then git -C /opt/transcribe-api pull --ff-only; else git clone $RepoUrl /opt/transcribe-api; fi"
    'git -C /opt/transcribe-api log --oneline -1'
    # HF token into tmpfs only; it never touches the disk
    'install -d -m 700 /run/secrets'
    "(umask 077; aws ssm get-parameter --region $Region --name /transcribe-api/hf-token --with-decryption --query Parameter.Value --output text > /run/secrets/hf_token)"
    'cd /opt/transcribe-api/docker/vllm'
    'docker compose up -d --build --quiet-pull 2>&1 | tail -n 5'
    'echo "Waiting for vLLM /health (weights download and load on first start)..."'
    'i=0; while [ $i -lt 180 ]; do if curl -sf localhost:8000/health >/dev/null; then echo "vLLM is healthy after $((i*10)) s"; exit 0; fi; i=$((i+1)); sleep 10; done'
    'echo "vLLM not healthy after 30 minutes. Last logs:"; docker compose logs --tail 40; exit 1'
)

Invoke-RemoteScript -InstanceId $gpuId -Lines $remote -Comment 'deploy-model'
Write-Host 'vLLM is up on the GPU instance. Next: /serve-model'
