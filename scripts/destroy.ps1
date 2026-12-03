# Delete all the AWS infrastructure in two steps, so the plan can be reviewed first:
#   pwsh scripts/destroy.ps1 -Plan    terraform plan -destroy, saved to terraform/destroy.tfplan
#   pwsh scripts/destroy.ps1 -Apply   apply exactly that saved plan, then check nothing is left
# The HF token is needed only because the variable is required; it is not sent anywhere.

param([switch]$Plan, [switch]$Apply)
. "$PSScriptRoot\common.ps1"
if ($Plan -eq $Apply) { throw 'Pass exactly one of -Plan or -Apply' }

$tf = "-chdir=$RepoRoot\terraform"
$planFile = 'destroy.tfplan'
$env:TF_VAR_hf_token = Get-DotEnv 'HF_TOKEN'

if ($Plan) {
    terraform $tf init -input=false | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'terraform init failed' }
    terraform $tf plan -destroy -input=false "-out=$planFile"
    if ($LASTEXITCODE -ne 0) { throw 'terraform plan -destroy failed' }
    Write-Host "`nPlan saved to terraform/$planFile. Apply it with: pwsh scripts/destroy.ps1 -Apply"
    exit 0
}

if (-not (Test-Path "$RepoRoot\terraform\$planFile")) { throw 'No saved plan: run with -Plan first' }
terraform $tf apply -input=false $planFile
$applied = $LASTEXITCODE
Remove-Item "$RepoRoot\terraform\$planFile"   # a saved plan is single-use
if ($applied -ne 0) { throw 'terraform destroy failed' }

# Anything still running with the project tag is still billing.
$left = aws ec2 describe-instances --region $Region `
    --filters 'Name=tag:project,Values=transcribe-api' 'Name=instance-state-name,Values=pending,running,stopping,stopped' `
    --query 'Reservations[].Instances[].InstanceId' --output text
if ($left) { throw "Instances still exist: $left" }
Write-Host 'No transcribe-api instances left in us-east-1.'

if (Test-Path $WorkDir) { Remove-Item -Recurse -Force $WorkDir; Write-Host "Removed local test files in $WorkDir" }
