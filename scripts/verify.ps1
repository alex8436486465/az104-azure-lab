<#
.SYNOPSIS
  Proves the lab works: each check maps to an AZ-104 skill area.
#>
[CmdletBinding()]
param(
    [string] $Prefix = 'az104'
)

$ErrorActionPreference = 'Continue'
$rg = @{
    ops     = "rg-$Prefix-ops"
    network = "rg-$Prefix-network"
    storage = "rg-$Prefix-storage"
    compute = "rg-$Prefix-compute"
}
$pass = 0; $fail = 0
function Check([string] $name, [bool] $ok, [string] $detail = '') {
    if ($ok) { $script:pass++; Write-Host "  [PASS] $name" -ForegroundColor Green }
    else     { $script:fail++; Write-Host "  [FAIL] $name" -ForegroundColor Red }
    if ($detail) { Write-Host "         $detail" -ForegroundColor DarkGray }
}

# ---------------------------------------------------------------- Governance
Write-Host "`n1. Identity & governance" -ForegroundColor Cyan
$role = az role definition list --custom-role-only true --query "[?roleName=='$($Prefix.ToUpper()) Lab VM Operator'] | [0].roleName" -o tsv
Check 'Custom RBAC role exists' ([bool]$role) $role

$assignments = az policy assignment list -g $rg.compute --query "[].displayName" -o tsv
Check 'Policy assignments on compute RG' (($assignments | Measure-Object).Count -ge 3) ($assignments -join '; ')

$lock = az lock list -g $rg.network --query "[0].level" -o tsv
Check 'CanNotDelete lock on network RG' ($lock -eq 'CanNotDelete')

$untagged = az resource list -g $rg.compute --query "[?tags.project==null].name" -o tsv
Check 'Every compute resource carries the project tag' (-not $untagged) "untagged: $untagged"

# Policy should DENY a large VM size. Validate-only, nothing is created.
$denyTest = az deployment group validate -g $rg.compute --template-file (Join-Path $PSScriptRoot 'policy-deny-test.json') 2>&1 | Out-String
$denyReason = if ($denyTest -match "Reasons: '([^']+)'") { $Matches[1] } else { '' }
Check 'Policy denies a disallowed VM size (validate only)' ($denyTest -match 'RequestDisallowedByPolicy') $denyReason

# ---------------------------------------------------------------- Networking
Write-Host "`n2. Networking" -ForegroundColor Cyan
$peer = az network vnet peering list -g $rg.network --vnet-name "vnet-$Prefix-hub" --query "[0].peeringState" -o tsv
Check 'Hub <-> spoke peering Connected' ($peer -eq 'Connected')

$fqdn = az network public-ip show -g $rg.compute -n "pip-$Prefix-web" --query dnsSettings.fqdn -o tsv
$hosts = @{}
1..12 | ForEach-Object {
    try {
        $r = Invoke-WebRequest "http://$fqdn" -UseBasicParsing -TimeoutSec 10 -Headers @{ Connection = 'close' }
        if ($r.Content -match 'instance <code>([^<]+)</code>') { $hosts[$Matches[1]] = $true }
    } catch {}
}
Check 'Load balancer serves the web tier' ($hosts.Count -ge 1) "http://$fqdn -> instances seen: $($hosts.Keys -join ', ')"

$route = az network route-table route list -g $rg.network --route-table-name "rt-$Prefix-spoke-app" --query "[0].nextHopType" -o tsv
Check 'UDR sends on-prem traffic to the hub NVA' ($route -eq 'VirtualAppliance')

# ---------------------------------------------------------------- Storage
Write-Host "`n3. Storage" -ForegroundColor Cyan
$sa = az storage account list -g $rg.storage --query "[0].name" -o tsv
$saProps = az storage account show -g $rg.storage -n $sa --query "{d:networkRuleSet.defaultAction,k:allowSharedKeyAccess,v:minimumTlsVersion}" -o json | ConvertFrom-Json
Check 'Storage firewall default action is Deny' ($saProps.d -eq 'Deny')
Check 'Shared key access disabled (Entra ID only)' ($saProps.k -eq $false)

$local = az storage blob list --account-name $sa -c appdata --auth-mode login -o tsv 2>&1 | Out-String
Check 'Data plane blocked from the public internet' ($local -match 'AuthorizationFailure|not authorized|403|blocked by network rules') 'request from this machine was refused by the storage firewall'

# From inside the VNet: managed identity token -> private endpoint -> blob upload.
$vm = "vm-$Prefix-app01"
$script = @"
host=$sa.blob.core.windows.net
echo "DNS: `$(getent hosts `$host)"
TOKEN=`$(curl -s -H Metadata:true 'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https://storage.azure.com/' | python3 -c 'import sys,json;print(json.load(sys.stdin)["access_token"])')
code=`$(curl -s -o /dev/null -w '%{http_code}' -X PUT -H "Authorization: Bearer `$TOKEN" -H 'x-ms-version: 2023-11-03' -H 'x-ms-blob-type: BlockBlob' --data "written by `$(hostname) via managed identity at `$(date -u +%FT%TZ)" "https://`$host/appdata/verify.txt")
echo "PUT status: `$code"
"@
$scriptFile = Join-Path ([IO.Path]::GetTempPath()) 'az104-verify.sh'
Set-Content -Path $scriptFile -Value ($script -replace "`r", '') -NoNewline
$run = az vm run-command invoke -g $rg.compute -n $vm --command-id RunShellScript --scripts "@$scriptFile" --query "value[0].message" -o tsv 2>&1 | Out-String
Remove-Item $scriptFile -ErrorAction SilentlyContinue
$privateIp = $run -match 'DNS: 10\.1\.3\.'
Check 'Blob name resolves to the private endpoint (10.1.3.x)' $privateIp
Check 'VM managed identity can write a blob over Private Link' ($run -match 'PUT status: 201') (($run -split "`n" | Where-Object { $_ -match 'DNS:|PUT' }) -join ' | ')

# ---------------------------------------------------------------- Compute
Write-Host "`n4. Compute" -ForegroundColor Cyan
$cap = az vmss show -g $rg.compute -n "vmss-$Prefix-web" --query sku.capacity -o tsv
Check 'Scale set running' ([int]$cap -ge 1) "capacity $cap"
$as = az monitor autoscale show -g $rg.compute -n "autoscale-vmss-$Prefix-web" --query "profiles[0].capacity" -o json | ConvertFrom-Json
Check 'Autoscale profile attached' ([bool]$as) "min $($as.minimum) / default $($as.default) / max $($as.maximum)"
$app = az vm run-command invoke -g $rg.compute -n $vm --command-id RunShellScript --scripts "df -h /data | tail -1; curl -s localhost:8080" --query "value[0].message" -o tsv 2>&1 | Out-String
Check 'Data disk mounted at /data and app tier serving :8080' ($app -match '/data' -and $app -match 'AZ-104 app tier')

# ---------------------------------------------------------------- Monitoring & backup
Write-Host "`n5. Monitoring & backup" -ForegroundColor Cyan
$alerts = (az monitor metrics alert list -g $rg.ops -o json | ConvertFrom-Json).Count
Check 'Metric alerts configured' ([int]$alerts -ge 3) "$alerts metric alerts"
$item = az backup item list -g $rg.ops -v "rsv-$Prefix-lab" --backup-management-type AzureIaasVM --query "[0].properties.{state:protectionState,status:protectionStatus}" -o json | ConvertFrom-Json
Check 'App VM protected by Recovery Services vault' ([bool]$item) "state: $($item.state)"
$vmId = az vm show -g $rg.compute -n $vm --query id -o tsv
$dcra = (az rest --method get --url "https://management.azure.com$vmId/providers/Microsoft.Insights/dataCollectionRuleAssociations?api-version=2022-06-01" -o json | ConvertFrom-Json).value.Count
Check 'VM associated with a Data Collection Rule' ([int]$dcra -ge 1)

Write-Host "`n$pass passed, $fail failed" -ForegroundColor $(if ($fail) { 'Yellow' } else { 'Green' })
