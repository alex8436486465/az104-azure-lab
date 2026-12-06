<#
.SYNOPSIS
  Removes everything the lab created, including the subscription-level pieces
  (custom role, budget, Activity Log diagnostic setting) and the lock.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string] $Prefix = 'az104',
    [switch] $DeleteOperatorGroup,
    [switch] $Force
)

$ErrorActionPreference = 'Continue'
$rgs = "rg-$Prefix-compute", "rg-$Prefix-storage", "rg-$Prefix-network", "rg-$Prefix-ops"

if (-not $Force) {
    $sub = az account show --query name -o tsv
    $answer = Read-Host "Delete $($rgs -join ', ') and lab subscription settings in '$sub'? Type 'yes'"
    if ($answer -ne 'yes') { Write-Host 'Cancelled.'; return }
}

# 1. Lock — must go first or the network RG cannot be deleted.
foreach ($id in az lock list -g "rg-$Prefix-network" --query "[].id" -o tsv) {
    Write-Host "Removing lock $id"
    az lock delete --ids $id
}

# 2. Backup — stop protection and delete recovery points so the vault can be removed.
$vault = "rsv-$Prefix-lab"
foreach ($item in az backup item list -g "rg-$Prefix-ops" -v $vault --backup-management-type AzureIaasVM --query "[].{c:properties.containerName,n:name}" -o json 2>$null | ConvertFrom-Json) {
    Write-Host "Stopping backup and deleting recovery points for $($item.n)"
    az backup protection disable -g "rg-$Prefix-ops" -v $vault -c $item.c -i $item.n `
        --backup-management-type AzureIaasVM --delete-backup-data true --yes
}

# 3. Resource groups (compute first so nothing references the network).
foreach ($rg in $rgs) {
    if ((az group exists -n $rg) -eq 'true') {
        Write-Host "Deleting $rg ..."
        az group delete -n $rg --yes
    }
}

# 4. Subscription-scope leftovers.
az monitor diagnostic-settings subscription delete --name "diag-$Prefix-activitylog" --yes 2>$null
az consumption budget delete --budget-name "budget-$Prefix-lab" 2>$null
$roleName = "$($Prefix.ToUpper()) Lab VM Operator"
foreach ($id in az role definition list --custom-role-only true --query "[?roleName=='$roleName'].name" -o tsv) {
    Write-Host "Deleting custom role $roleName"
    az role definition delete --name $id
}
if ($DeleteOperatorGroup) {
    $g = az ad group list --display-name "$($Prefix.ToUpper())-Lab-VM-Operators" --query "[0].id" -o tsv
    if ($g) { az ad group delete --group $g }
}

Write-Host 'Lab removed.' -ForegroundColor Green
