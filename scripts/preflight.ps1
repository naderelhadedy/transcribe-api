# Read-only checks before spending money: tools, accounts, quota, secrets in .env.
# Usage: pwsh scripts/preflight.ps1     Exit code 1 if any check FAILs.

. "$PSScriptRoot\common.ps1"
$ErrorActionPreference = 'Continue'   # run every check even if one fails
$results = [System.Collections.Generic.List[object]]::new()

function Check([string]$Name, [scriptblock]$Test) {
    try {
        $r = & $Test
        $status, $detail = $r[0], $r[1]
    } catch {
        $status, $detail = 'FAIL', $_.Exception.Message
    }
    $results.Add([pscustomobject]@{ Status = $status; Check = $Name; Detail = $detail })
}

Check 'AWS CLI' {
    $v = aws --version 2>&1
    if ($LASTEXITCODE -eq 0) { 'PASS', "$v".Split(' ')[0] } else { 'FAIL', 'not installed' }
}

Check 'Session Manager plugin' {
    $v = session-manager-plugin --version 2>&1
    if ($LASTEXITCODE -eq 0) { 'PASS', "$v" } else { 'FAIL', 'not installed: https://s3.amazonaws.com/session-manager-downloads/plugin/latest/windows/SessionManagerPluginSetup.exe' }
}

Check 'Terraform ~> 1.15' {
    $v = (terraform -version -json | ConvertFrom-Json).terraform_version
    if ([version]$v -ge [version]'1.15.0' -and ([version]$v).Major -eq 1) { 'PASS', $v } else { 'FAIL', "found $v" }
}

Check 'AWS credentials' {
    $arn = aws sts get-caller-identity --query Arn --output text 2>&1
    if ($LASTEXITCODE -eq 0) { 'PASS', "$arn" } else { 'FAIL', 'aws sts get-caller-identity failed: run aws configure' }
}

Check 'GPU vCPU quota (L-DB2E81BA)' {
    $q = aws service-quotas get-service-quota --region $Region --service-code ec2 --quota-code L-DB2E81BA `
        --query Quota.Value --output text 2>&1
    if ($LASTEXITCODE -ne 0) { return 'FAIL', 'could not read the quota' }
    if ([double]$q -ge 4) { 'PASS', "$q vCPUs (g5.xlarge needs 4)" }
    else { 'FAIL', "${q} vCPUs: request at least 4 in Service Quotas > EC2 > Running On-Demand G and VT instances" }
}

Check 'HCP Terraform login' {
    $creds = Join-Path $env:APPDATA 'terraform.d\credentials.tfrc.json'
    if ((Test-Path $creds) -and (Get-Content $creds -Raw) -match 'app\.terraform\.io') { 'PASS', 'token for app.terraform.io found' }
    else { 'FAIL', 'run: terraform login' }
}

foreach ($key in 'HF_TOKEN', 'AUTH0_CLIENT_ID', 'AUTH0_CLIENT_SECRET') {
    Check ".env $key" { Get-DotEnv $key | Out-Null; 'PASS', 'set' }
}

Check 'HF access to the gated model' {
    $hfToken = Get-DotEnv 'HF_TOKEN'
    $code = curl.exe -s -o NUL -w '%{http_code}' -I -L -H "Authorization: Bearer $hfToken" `
        "https://huggingface.co/$Model/resolve/main/config.json"
    switch ($code) {
        '200'   { 'PASS', 'token can download the weights' }
        '401'   { 'FAIL', 'HF_TOKEN is invalid' }
        '403'   { 'FAIL', "accept the model's terms on its Hugging Face page" }
        default { 'FAIL', "unexpected HTTP $code" }
    }
}

Check 'Auth0 M2M credentials' {
    $body = @{
        client_id = Get-DotEnv 'AUTH0_CLIENT_ID'; client_secret = Get-DotEnv 'AUTH0_CLIENT_SECRET'
        audience = 'https://transcribe-api'; grant_type = 'client_credentials'
    } | ConvertTo-Json
    $r = Invoke-RestMethod -Method Post -Uri 'https://dev-de5a0qyozcpgq4s1.us.auth0.com/oauth/token' `
        -ContentType 'application/json' -Body $body
    if ($r.scope -match 'transcribe:access') { 'PASS', 'token issued with transcribe:access' }
    else { 'FAIL', "token issued without transcribe:access (scope: '$($r.scope)')" }
}

Check 'Repo is public (instances clone it)' {
    $code = curl.exe -s -o NUL -w '%{http_code}' ($RepoUrl -replace '\.git$', '')
    if ($code -eq '200') { 'PASS', $RepoUrl } else { 'FAIL', "HTTP ${code}: make the repo public" }
}

Check 'Python openai package (infer-model)' {
    & $Python -c "import openai" 2>$null
    if ($LASTEXITCODE -eq 0) { 'PASS', "installed ($Python)" }
    else { 'WARN', "not in $Python; install: venv\Scripts\pip install -r requirements/dev.txt (only /infer-model needs it)" }
}

$results | Format-Table -AutoSize -Wrap | Out-Host
$failed = @($results | Where-Object Status -eq 'FAIL').Count
if ($failed) { Write-Host "$failed check(s) failed."; exit 1 }
Write-Host 'All required checks passed.'
