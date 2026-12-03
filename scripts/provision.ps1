# Create the AWS infrastructure in two steps, so the plan can be reviewed first:
#   pwsh scripts/provision.ps1 -Plan    terraform plan, saved to terraform/provision.tfplan
#   pwsh scripts/provision.ps1 -Apply   apply exactly that saved plan, then wait for SSM
# The HF token comes from .env into TF_VAR_hf_token for this process only. The variable is
# ephemeral, so the saved plan never contains it.

param([switch]$Plan, [switch]$Apply)
. "$PSScriptRoot\common.ps1"
if ($Plan -eq $Apply) { throw 'Pass exactly one of -Plan or -Apply' }

$tf = "-chdir=$RepoRoot\terraform"
$planFile = 'provision.tfplan'
$env:TF_VAR_hf_token = Get-DotEnv 'HF_TOKEN'

if ($Plan) {
    terraform $tf init -input=false | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'terraform init failed' }
    terraform $tf plan -input=false "-out=$planFile"
    if ($LASTEXITCODE -ne 0) { throw 'terraform plan failed' }
    Write-Host "`nPlan saved to terraform/$planFile. Apply it with: pwsh scripts/provision.ps1 -Apply"
    exit 0
}

if (-not (Test-Path "$RepoRoot\terraform\$planFile")) { throw 'No saved plan: run with -Plan first' }

# Terraform's own output streams as usual. The AWS provider's debug log goes to stderr and
# is only filtered in memory, never saved: it holds request bodies, the HF token among them.
# If the apply is still running after a minute (no g5.xlarge capacity in the zone, say),
# the AWS errors in that log are printed every 30 s as "[apply NNs] ..." lines.
$env:TF_LOG_PROVIDER = 'DEBUG'
$psi = [Diagnostics.ProcessStartInfo]::new('terraform')
foreach ($arg in $tf, 'apply', '-input=false', $planFile) { $psi.ArgumentList.Add($arg) }
$psi.UseShellExecute = $false
$psi.RedirectStandardError = $true
$psi.StandardErrorEncoding = [Text.Encoding]::UTF8
$proc = [Diagnostics.Process]::Start($psi)
Remove-Item Env:TF_LOG_PROVIDER

$awsErrors = [ordered]@{}   # "Code: Message" -> times seen
$start = Get-Date
$nextReport = 60
$lastReport = ''
$pending = $proc.StandardError.ReadLineAsync()
while ($true) {
    if ($pending.Wait(1000)) {
        $line = $pending.Result
        if ($null -eq $line) { break }   # stderr closed: terraform has finished
        $pending = $proc.StandardError.ReadLineAsync()
        if ($line -match '^\d{4}-\d\d-\d\dT\S+ \[[A-Z]+\]' -or $line -match '^\s+\|') {
            if ($line -match '<Code>([^<]+)</Code>(?:\s|\\n)*<Message>([^<]*)</Message>') {
                $key = "$($Matches[1]): $([Net.WebUtility]::HtmlDecode($Matches[2]))"
                $awsErrors[$key] = 1 + [int]$awsErrors[$key]
            }
        } else {
            [Console]::Error.WriteLine($line)   # terraform's own messages, errors included
        }
    }
    $elapsed = [int]((Get-Date) - $start).TotalSeconds
    if ($elapsed -ge $nextReport) {
        $report = if ($awsErrors.Count) {
            ($awsErrors.GetEnumerator() | ForEach-Object { "[apply ${elapsed}s] AWS error x$($_.Value): $($_.Key)" }) -join "`n"
        } else { "[apply ${elapsed}s] still running, no AWS errors so far" }
        if (($report -replace '\[apply \d+s\]') -ne ($lastReport -replace '\[apply \d+s\]')) { Write-Host $report }
        $lastReport = $report
        $nextReport += 30
    }
}
$proc.WaitForExit()
$applied = $proc.ExitCode
Remove-Item "$RepoRoot\terraform\$planFile"   # a saved plan is single-use
if ($applied -ne 0) { throw 'terraform apply failed' }

$appId = Get-TfOutput 'app_instance_id'
$gpuId = Get-TfOutput 'gpu_instance_id'
Wait-SsmOnline $gpuId
Wait-SsmOnline $appId

Write-Host "`nApp public IP:  $(Get-TfOutput 'app_public_ip')"
Write-Host "GPU private IP: $(Get-TfOutput 'gpu_private_ip')"
Write-Host "App instance:   $appId"
Write-Host "GPU instance:   $gpuId"
Write-Host 'Billing has started (about $1.05/hour). Next: /deploy-model'
