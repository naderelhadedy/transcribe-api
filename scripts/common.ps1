# Shared helpers for the scripts in this folder. Dot-source it: . "$PSScriptRoot\common.ps1"
# Secrets read here (from .env) are only ever passed on, never printed.

$ErrorActionPreference = 'Stop'

# The AWS CLI writes cp1252 on Windows and fails on characters like '→' in its output;
# make it write UTF-8, and PowerShell read its output as UTF-8.
$env:PYTHONUTF8 = '1'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

$RepoRoot = Split-Path $PSScriptRoot -Parent
$Region   = 'us-east-1'
$Model    = 'CohereLabs/cohere-transcribe-arabic-07-2026'   # must match docker/vllm/compose.yaml
$WorkDir  = Join-Path ([IO.Path]::GetTempPath()) 'transcribe-api'  # test responses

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
    if ($LASTEXITCODE -ne 0 -or -not $value) { throw "terraform output $Name is empty: create the infrastructure first (docs/runbook.md, step 2)" }
    return $value
}
