// =============================================================================
// AZ-104 Hub-and-Spoke Lab — subscription-scope entry point
//
// Deploys a small but complete Azure environment that exercises every
// AZ-104 skill area:
//   1. Identities & governance  -> RBAC (custom role), Azure Policy, locks, tags, budget
//   2. Storage                  -> StorageV2, lifecycle, versioning, file share, private endpoint, firewall
//   3. Compute                  -> VM Scale Set + autoscale, standalone VM, managed identity, App Service
//   4. Networking               -> hub-spoke VNets, peering, NSG/ASG, UDR, Standard LB, private DNS
//   5. Monitoring & backup      -> Log Analytics, diagnostic settings, AMA/DCR, alerts, Recovery Services vault
// =============================================================================
targetScope = 'subscription'

@description('Azure region for every regional resource.')
param location string = 'uksouth'

@description('Short prefix used in every resource name.')
@maxLength(8)
param prefix string = 'az104'

@description('Admin username for the Linux VMs.')
param adminUsername string = 'azureadmin'

@description('SSH public key for the Linux VMs (password auth is disabled).')
@secure()
param sshPublicKey string

@description('Email address that receives alert and budget notifications.')
param alertEmail string

@description('VM size used by the scale set and the standalone VM.')
param vmSize string = 'Standard_B2ats_v2'

@description('Initial number of VM Scale Set instances.')
@minValue(1)
@maxValue(3)
param vmssInstanceCount int = 1

@description('Object ID of an Entra ID group to receive the custom "VM Operator" role. Leave empty to skip.')
param operatorGroupObjectId string = ''

@description('Monthly budget (in the billing currency) for the lab resource groups. 0 disables the budget.')
param monthlyBudget int = 50

@description('First day of the current month, used as the budget start date.')
param budgetStartDate string = '${utcNow('yyyy-MM')}-01'

@description('Deploy Azure Bastion (Basic SKU, ~£110/month). Off by default to keep the lab cheap.')
param deployBastion bool = false

@description('Deploy a Free (F1) Linux App Service plan and web app. Off by default: many subscriptions have 0 F1 quota until requested.')
param deployAppService bool = false

@description('Owner tag value.')
param ownerTag string = 'az104-lab'

var tags = {
  project: 'az104-lab'
  environment: 'lab'
  owner: ownerTag
  costCenter: 'learning'
  managedBy: 'bicep'
}

var rgNames = {
  ops: 'rg-${prefix}-ops'
  network: 'rg-${prefix}-network'
  storage: 'rg-${prefix}-storage'
  compute: 'rg-${prefix}-compute'
}

// -----------------------------------------------------------------------------
// Resource groups
// -----------------------------------------------------------------------------
resource rgOps 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: rgNames.ops
  location: location
  tags: tags
}

resource rgNetwork 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: rgNames.network
  location: location
  tags: tags
}

resource rgStorage 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: rgNames.storage
  location: location
  tags: tags
}

resource rgCompute 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: rgNames.compute
  location: location
  tags: tags
}

// -----------------------------------------------------------------------------
// 1. Governance — custom RBAC role (subscription scope) + per-RG policy, locks
// -----------------------------------------------------------------------------
module rbac 'modules/governance/rbac.bicep' = {
  name: 'governance-rbac'
  params: {
    prefix: prefix
    operatorGroupObjectId: operatorGroupObjectId
    computeResourceGroupName: rgCompute.name
  }
}

module policyOps 'modules/governance/policy.bicep' = {
  name: 'governance-policy-ops'
  scope: rgOps
  params: {
    location: location
    allowedVmSizes: []
  }
}

module policyNetwork 'modules/governance/policy.bicep' = {
  name: 'governance-policy-network'
  scope: rgNetwork
  params: {
    location: location
    allowedVmSizes: []
  }
}

module policyStorage 'modules/governance/policy.bicep' = {
  name: 'governance-policy-storage'
  scope: rgStorage
  params: {
    location: location
    allowedVmSizes: []
  }
}

module policyCompute 'modules/governance/policy.bicep' = {
  name: 'governance-policy-compute'
  scope: rgCompute
  params: {
    location: location
    allowedVmSizes: [
      vmSize
      'Standard_B1s'
      'Standard_B2ts_v2'
      'Standard_B2als_v2'
    ]
  }
}

module budget 'modules/governance/budget.bicep' = if (monthlyBudget > 0) {
  name: 'governance-budget'
  params: {
    prefix: prefix
    amount: monthlyBudget
    startDate: budgetStartDate
    contactEmail: alertEmail
    resourceGroupNames: [
      rgOps.name
      rgNetwork.name
      rgStorage.name
      rgCompute.name
    ]
  }
}

// -----------------------------------------------------------------------------
// 5a. Monitoring foundations (needed by everything else for diagnostics)
// -----------------------------------------------------------------------------
module monitoring 'modules/monitor/monitoring.bicep' = {
  name: 'ops-monitoring'
  scope: rgOps
  params: {
    location: location
    prefix: prefix
    tags: tags
    alertEmail: alertEmail
  }
}

module activityLog 'modules/monitor/activity-log.bicep' = {
  name: 'ops-activity-log'
  params: {
    prefix: prefix
    workspaceId: monitoring.outputs.workspaceId
  }
}

// -----------------------------------------------------------------------------
// 4. Networking
// -----------------------------------------------------------------------------
module network 'modules/network/network.bicep' = {
  name: 'network'
  scope: rgNetwork
  params: {
    location: location
    prefix: prefix
    tags: tags
    workspaceId: monitoring.outputs.workspaceId
    deployBastion: deployBastion
  }
}

module networkLock 'modules/governance/lock.bicep' = {
  name: 'governance-lock-network'
  scope: rgNetwork
  params: {
    lockName: 'lock-${prefix}-network-nodelete'
  }
  dependsOn: [
    network
  ]
}

// -----------------------------------------------------------------------------
// 2. Storage
// -----------------------------------------------------------------------------
module storage 'modules/storage/storage.bicep' = {
  name: 'storage'
  scope: rgStorage
  params: {
    location: location
    prefix: prefix
    tags: tags
    privateEndpointSubnetId: network.outputs.peSubnetId
    allowedSubnetId: network.outputs.appSubnetId
    blobPrivateDnsZoneId: network.outputs.blobPrivateDnsZoneId
    workspaceId: monitoring.outputs.workspaceId
  }
}

// -----------------------------------------------------------------------------
// 3. Compute
// -----------------------------------------------------------------------------
module compute 'modules/compute/compute.bicep' = {
  name: 'compute'
  scope: rgCompute
  params: {
    location: location
    prefix: prefix
    tags: tags
    vmSize: vmSize
    adminUsername: adminUsername
    sshPublicKey: sshPublicKey
    vmssInstanceCount: vmssInstanceCount
    webSubnetId: network.outputs.webSubnetId
    appSubnetId: network.outputs.appSubnetId
    webAsgId: network.outputs.webAsgId
    appAsgId: network.outputs.appAsgId
    dataCollectionRuleId: monitoring.outputs.dataCollectionRuleId
    workspaceId: monitoring.outputs.workspaceId
  }
  dependsOn: [
    policyCompute
  ]
}

module appService 'modules/compute/appservice.bicep' = if (deployAppService) {
  name: 'compute-appservice'
  scope: rgCompute
  params: {
    location: location
    prefix: prefix
    tags: tags
    workspaceId: monitoring.outputs.workspaceId
  }
}

// Managed identity of the standalone VM -> Storage Blob Data Contributor
module storageRbac 'modules/storage/storage-rbac.bicep' = {
  name: 'storage-rbac'
  scope: rgStorage
  params: {
    storageAccountName: storage.outputs.storageAccountName
    principalId: compute.outputs.vmPrincipalId
  }
}

// -----------------------------------------------------------------------------
// 5b. Backup + alerts (need the compute resources)
// -----------------------------------------------------------------------------
module backup 'modules/monitor/backup.bicep' = {
  name: 'ops-backup'
  scope: rgOps
  params: {
    location: location
    prefix: prefix
    tags: tags
    vmId: compute.outputs.vmId
    vmName: compute.outputs.vmName
    vmResourceGroupName: rgCompute.name
    workspaceId: monitoring.outputs.workspaceId
  }
}

module alerts 'modules/monitor/alerts.bicep' = {
  name: 'ops-alerts'
  scope: rgOps
  params: {
    prefix: prefix
    tags: tags
    actionGroupId: monitoring.outputs.actionGroupId
    vmssId: compute.outputs.vmssId
    vmId: compute.outputs.vmId
    loadBalancerId: compute.outputs.loadBalancerId
  }
}

// -----------------------------------------------------------------------------
// Outputs
// -----------------------------------------------------------------------------
output resourceGroups object = rgNames
output webUrl string = 'http://${compute.outputs.loadBalancerFqdn}'
output appServiceUrl string = deployAppService ? appService!.outputs.url : ''
output storageAccountName string = storage.outputs.storageAccountName
output vmName string = compute.outputs.vmName
output vmssName string = compute.outputs.vmssName
output workspaceName string = monitoring.outputs.workspaceName
output recoveryVaultName string = backup.outputs.vaultName
output customRoleName string = rbac.outputs.roleName
