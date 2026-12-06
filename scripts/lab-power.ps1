<#
.SYNOPSIS
  Starts or deallocates every lab VM. Deallocated VMs stop compute billing;
  only their disks (~£1/month) keep costing.

.EXAMPLE
  ./scripts/lab-power.ps1 -Action Stop
  ./scripts/lab-power.ps1 -Action Start
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Start', 'Stop')] [string] $Action,
    [string] $Prefix = 'az104'
)

$rg = "rg-$Prefix-compute"
$vm = "vm-$Prefix-app01"
$vmss = "vmss-$Prefix-web"

if ($Action -eq 'Stop') {
    Write-Host "Deallocating $vm and $vmss ..."
    az vm deallocate -g $rg -n $vm --no-wait
    az vmss deallocate -g $rg -n $vmss --no-wait
} else {
    Write-Host "Starting $vm and $vmss ..."
    az vm start -g $rg -n $vm --no-wait
    az vmss start -g $rg -n $vmss --no-wait
}
Write-Host "Requested. Check with: az vm list -g $rg -d --query `"[].{name:name,power:powerState}`" -o table"
