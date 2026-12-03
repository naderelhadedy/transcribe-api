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
terraform $tf apply -input=false $planFile
$applied = $LASTEXITCODE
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
