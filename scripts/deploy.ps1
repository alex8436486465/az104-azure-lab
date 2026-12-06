<#
.SYNOPSIS
  Deploys the AZ-104 hub-and-spoke lab to the current Azure subscription.

.EXAMPLE
  ./scripts/deploy.ps1 -AlertEmail you@example.com -CreateOperatorGroup
#>
[CmdletBinding()]
param(
    [string] $Location = 'uksouth',
    [string] $Prefix = 'az104',
    [string] $AlertEmail,
    [int]    $VmssInstanceCount = 1,
    [int]    $MonthlyBudget = 50,
    [switch] $CreateOperatorGroup,
    [switch] $DeployBastion,
    [switch] $DeployAppService,
    [switch] $WhatIf
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$template = Join-Path $root 'infra/main.bicep'

function Invoke-Az {
    # Runs az and throws if it fails (az does not throw on its own in PowerShell).
    $out = & az @args
    if ($LASTEXITCODE -ne 0) { throw "az $($args[0..1] -join ' ') failed (exit $LASTEXITCODE) - see the error above" }
    $out
}

$account = Invoke-Az account show -o json | ConvertFrom-Json
Write-Host "Subscription: $($account.name) ($($account.id))" -ForegroundColor Cyan

if (-not $AlertEmail) { $AlertEmail = $account.user.name }

# --- Resource providers ------------------------------------------------------
$providers = 'Microsoft.Compute', 'Microsoft.Network', 'Microsoft.Storage', 'Microsoft.RecoveryServices',
             'Microsoft.OperationalInsights', 'Microsoft.Insights', 'Microsoft.AlertsManagement',
             'Microsoft.PolicyInsights', 'Microsoft.Web', 'Microsoft.Consumption', 'Microsoft.DevTestLab'
foreach ($p in $providers) {
    $state = Invoke-Az provider show -n $p --query registrationState -o tsv
    if ($state -ne 'Registered') {
        Write-Host "Registering $p ..."
        Invoke-Az provider register -n $p --wait | Out-Null
    }
}

# --- SSH key (kept outside the repo) -----------------------------------------
$keyPath = Join-Path $HOME '.ssh/az104lab'
if (-not (Test-Path "$keyPath.pub")) {
    New-Item -ItemType Directory -Force (Split-Path $keyPath) | Out-Null
    Write-Host "Generating SSH key $keyPath"
    ssh-keygen -t rsa -b 4096 -f $keyPath -N '""' -C 'az104-lab' | Out-Null
}
$sshPublicKey = (Get-Content "$keyPath.pub" -Raw).Trim()

# --- Optional Entra ID group for the custom RBAC role ------------------------
$groupId = ''
if ($CreateOperatorGroup) {
    $groupName = "$($Prefix.ToUpper())-Lab-VM-Operators"
    $groupId = Invoke-Az ad group list --display-name $groupName --query '[0].id' -o tsv
    if (-not $groupId) {
        Write-Host "Creating Entra ID group $groupName"
        $groupId = Invoke-Az ad group create --display-name $groupName --mail-nickname "$Prefix-lab-vm-operators" `
            --description 'AZ-104 lab: may start/stop/restart lab VMs' --query id -o tsv
    }
}

# --- Deploy ------------------------------------------------------------------
$deploymentName = "$Prefix-lab-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
$params = @(
    "location=$Location"
    "prefix=$Prefix"
    "alertEmail=$AlertEmail"
    "sshPublicKey=$sshPublicKey"
    "vmssInstanceCount=$VmssInstanceCount"
    "monthlyBudget=$MonthlyBudget"
    "operatorGroupObjectId=$groupId"
    "deployBastion=$($DeployBastion.IsPresent.ToString().ToLower())"
    "deployAppService=$($DeployAppService.IsPresent.ToString().ToLower())"
)

if ($WhatIf) {
    Invoke-Az deployment sub what-if --name $deploymentName --location $Location --template-file $template --parameters @params
    return
}

Write-Host "Deploying $deploymentName to $Location (10-15 minutes) ..." -ForegroundColor Cyan
$result = Invoke-Az deployment sub create --name $deploymentName --location $Location `
    --template-file $template --parameters @params -o json | ConvertFrom-Json

$o = $result.properties.outputs
Write-Host "`nDeployment succeeded." -ForegroundColor Green
[pscustomobject]@{
    WebUrl         = $o.webUrl.value
    AppServiceUrl  = $o.appServiceUrl.value
    StorageAccount = $o.storageAccountName.value
    AppVm          = $o.vmName.value
    ScaleSet       = $o.vmssName.value
    LogAnalytics   = $o.workspaceName.value
    RecoveryVault  = $o.recoveryVaultName.value
    CustomRole     = $o.customRoleName.value
} | Format-List

Write-Host "Next: ./scripts/verify.ps1   (tear down with ./scripts/destroy.ps1)"
