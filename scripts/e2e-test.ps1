# Run the runbook's 9 live checks against the deployed API, from this machine, so every
# request takes a real caller's path (internet -> app public IP -> vLLM).
# Usage: pwsh scripts/e2e-test.ps1     Exit code 1 if any check fails.
# Takes about 2 minutes: it waits 60 s before the rate-limit check so the bucket is full.

. "$PSScriptRoot\common.ps1"

$appIp = Get-TfOutput 'app_public_ip'
$gpuId = Get-TfOutput 'gpu_instance_id'
$base = "http://${appIp}:8000"
$url = "$base/v1/audio/transcriptions"

$body = @{
    client_id = Get-DotEnv 'AUTH0_CLIENT_ID'; client_secret = Get-DotEnv 'AUTH0_CLIENT_SECRET'
    audience = 'https://transcribe-api'; grant_type = 'client_credentials'
} | ConvertTo-Json
$token = (Invoke-RestMethod -Method Post -Uri 'https://dev-de5a0qyozcpgq4s1.us.auth0.com/oauth/token' `
    -ContentType 'application/json' -Body $body).access_token
Remove-Variable body

$sample = Join-Path $RepoRoot 'samples\sample-below-5MB.m4a'
$bigFile = Join-Path $RepoRoot 'samples\sample-above-5MB.m4a'   # over the API's 5 MB limit
foreach ($f in $sample, $bigFile) { if (-not (Test-Path $f)) { throw "Missing test audio: $f" } }
New-Item -ItemType Directory -Force $WorkDir | Out-Null
$respFile = Join-Path $WorkDir 'response.json'

# POST a transcription; returns @{ Code = '200'; Body = '...' }.
function Send-Transcription([string]$File = $sample, [string]$ModelName = $Model, [string]$Token = $token) {
    $curlArgs = @('-s', '-m', '360', '-o', $respFile, '-w', '%{http_code}', $url,
        '-F', "file=@$File", '-F', "model=$ModelName", '-F', 'language=ar')
    if ($Token) { $curlArgs += @('-H', "Authorization: Bearer $Token") }
    $code = curl.exe @curlArgs
    $text = if (Test-Path $respFile) { Get-Content $respFile -Raw } else { '' }
    Remove-Item $respFile -ErrorAction SilentlyContinue
    return @{ Code = "$code"; Body = "$text" }
}

$results = [System.Collections.Generic.List[object]]::new()
function Record([int]$N, [string]$Name, [string]$Expected, [string]$Got, [bool]$Pass) {
    $short = if ($Got.Length -gt 90) { $Got.Substring(0, 90) + '...' } else { $Got }
    $results.Add([pscustomobject]@{ '#' = $N; Result = $(if ($Pass) { 'PASS' } else { 'FAIL' }); Check = $Name; Expected = $Expected; Got = $short })
    Write-Host ("{0} {1}. {2}" -f $(if ($Pass) { 'PASS' } else { 'FAIL' }), $N, $Name)
}

# 1. API is up
$code = curl.exe -s -m 10 -o NUL -w '%{http_code}' "$base/"
Record 1 'API is up' '200' $code ($code -eq '200')

# 2. Transcription
$r = Send-Transcription
$text = try { ($r.Body | ConvertFrom-Json).text } catch { '' }
Record 2 'Transcription' '200 + non-empty text' "$($r.Code) $text" ($r.Code -eq '200' -and $text)

# 3. No token
$r = Send-Transcription -Token ''
Record 3 'No token' '401' $r.Code ($r.Code -eq '401')

# 4. Bad token
$r = Send-Transcription -Token 'abc'
Record 4 'Bad token' '401' $r.Code ($r.Code -eq '401')

# 5. Not audio
$r = Send-Transcription -File (Join-Path $RepoRoot 'README.md')
Record 5 'Not audio' '400 (or 502)' "$($r.Code) $($r.Body)" ($r.Code -in '400', '502')

# 6. Over 5 MB
$r = Send-Transcription -File $bigFile
Record 6 'Over 5 MB' '413' $r.Code ($r.Code -eq '413')

# 7. Wrong model
$r = Send-Transcription -ModelName 'whisper-1'
Record 7 'Wrong model' '400' "$($r.Code) $($r.Body)" ($r.Code -eq '400' -and $r.Body -match 'not available')

# 8. Rate limit: 6 per minute per caller, so with a full bucket the 7th request is refused.
Write-Host 'Waiting 60 s so the rate-limit bucket is full again...'
Start-Sleep -Seconds 60
$codes = 1..7 | ForEach-Object { (Send-Transcription -File (Join-Path $RepoRoot 'README.md')).Code }
Record 8 'Rate limit' '7th is 429' ($codes -join ' ') ($codes[6] -eq '429' -and $codes[0] -ne '429')

# 9. vLLM closed to the internet
$gpuPublicIp = aws ec2 describe-instances --region $Region --instance-ids $gpuId `
    --query 'Reservations[0].Instances[0].PublicIpAddress' --output text
$code = curl.exe -s -m 5 -o NUL -w '%{http_code}' "http://${gpuPublicIp}:8000/health"
Record 9 'vLLM closed to the internet' 'timeout (000)' $code ($code -eq '000')

$results | Format-Table -AutoSize -Wrap | Out-Host
$failed = @($results | Where-Object Result -eq 'FAIL').Count
if ($failed) { Write-Host "$failed of 9 checks failed."; exit 1 }
Write-Host 'All 9 checks passed.'
