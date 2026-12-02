# Shared helpers for the scripts in this folder. Dot-source it: . "$PSScriptRoot\common.ps1"
# Secrets read here (from .env) are only ever passed on, never printed.

$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path $PSScriptRoot -Parent
$Region   = 'us-east-1'
$RepoUrl  = 'https://github.com/naderelhadedy/transcribe-api.git'
$Model    = 'CohereLabs/cohere-transcribe-arabic-07-2026'   # must match docker/vllm/compose.yaml
$SampleUrl = "https://huggingface.co/$Model/resolve/main/examples/sample1.wav"
$WorkDir  = Join-Path ([IO.Path]::GetTempPath()) 'transcribe-api'  # sample audio and test files
# The repo's venv if it exists (requirements/dev.txt goes there), else python on PATH.
$Python   = if (Test-Path "$RepoRoot\venv\Scripts\python.exe") { "$RepoRoot\venv\Scripts\python.exe" } else { 'python' }

# Value of NAME=value in the repo's .env, or an error naming the missing key.
function Get-DotEnv([string]$Name) {
    $envFile = Join-Path $RepoRoot '.env'
    if (-not (Test-Path $envFile)) { throw ".env not found at $envFile" }
    $line = Get-Content $envFile | Where-Object { $_ -match "^\s*$Name\s*=" } | Select-Object -First 1
    $value = if ($line) { ($line -replace "^\s*$Name\s*=\s*", '').Trim().Trim('"').Trim("'") } else { '' }
    if (-not $value) { throw "$Name is missing or empty in .env" }
    return $value
}

function Get-TfOutput([string]$Name) {
    $value = terraform "-chdir=$RepoRoot\terraform" output -raw $Name 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $value) { throw "terraform output $Name is empty: run /provision first" }
    return $value
}

# Run a shell script on an instance with SSM Run Command (as root) and wait for it.
# Prints the script's output; throws if it fails.
function Invoke-RemoteScript([string]$InstanceId, [string[]]$Lines, [int]$TimeoutSec = 3600, [string]$Comment = 'transcribe-api') {
    $paramsFile = Join-Path ([IO.Path]::GetTempPath()) "ssm-params-$([guid]::NewGuid()).json"
    @{ commands = $Lines; executionTimeout = @("$TimeoutSec") } | ConvertTo-Json | Set-Content $paramsFile -Encoding utf8NoBOM
    try {
        $commandId = aws ssm send-command --region $Region --instance-ids $InstanceId `
            --document-name AWS-RunShellScript --comment $Comment `
            --parameters "file://$paramsFile" --query Command.CommandId --output text
        if ($LASTEXITCODE -ne 0) { throw "aws ssm send-command failed" }
    } finally {
        Remove-Item $paramsFile -ErrorAction SilentlyContinue
    }
    Write-Host "Run Command $commandId on $InstanceId (follow it in the console: Systems Manager > Run Command)"

    $start = Get-Date
    do {
        Start-Sleep -Seconds 15
        $inv = aws ssm get-command-invocation --region $Region --command-id $commandId --instance-id $InstanceId 2>$null | ConvertFrom-Json
        $status = if ($inv) { $inv.Status } else { 'Pending' }
        Write-Host ("  {0,4}s  {1}" -f [int]((Get-Date) - $start).TotalSeconds, $status)
    } while ($status -in 'Pending', 'InProgress', 'Delayed')

    if ($inv.StandardOutputContent) { Write-Host $inv.StandardOutputContent }
    if ($status -ne 'Success') {
        if ($inv.StandardErrorContent) { Write-Host $inv.StandardErrorContent }
        throw "Remote script ended with status $status"
    }
}

# Wait until SSM reports the instance Online (it registers a minute or two after boot).
function Wait-SsmOnline([string]$InstanceId, [int]$TimeoutSec = 600) {
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        $ping = aws ssm describe-instance-information --region $Region `
            --filters "Key=InstanceIds,Values=$InstanceId" --query "InstanceInformationList[0].PingStatus" --output text 2>$null
        if ($ping -eq 'Online') { Write-Host "$InstanceId is Online in SSM"; return }
        Start-Sleep -Seconds 15
    }
    throw "$InstanceId did not come Online in SSM within $TimeoutSec s"
}

# The model's sample audio, downloaded once with the HF token (the model is gated).
function Get-SampleAudio {
    New-Item -ItemType Directory -Force $WorkDir | Out-Null
    $sample = Join-Path $WorkDir 'sample1.wav'
    if (-not (Test-Path $sample) -or (Get-Item $sample).Length -lt 10000) {
        $hfToken = Get-DotEnv 'HF_TOKEN'
        Invoke-WebRequest -Uri $SampleUrl -Headers @{ Authorization = "Bearer $hfToken" } -OutFile $sample
    }
    return $sample
}
