// Recovery Services vault, a daily VM backup policy and protection for the
// standalone VM.
// AZ-104: "Implement backup and recovery" — vaults, backup policies, VM backup.
param location string
param prefix string
param tags object
param vmId string
param vmName string
param vmResourceGroupName string
param workspaceId string

resource vault 'Microsoft.RecoveryServices/vaults@2024-04-01' = {
  name: 'rsv-${prefix}-lab'
  location: location
  tags: tags
  sku: {
    name: 'RS0'
    tier: 'Standard'
  }
  properties: {
    publicNetworkAccess: 'Enabled'
    redundancySettings: {
      standardTierStorageRedundancy: 'LocallyRedundant' // LRS keeps lab costs down; production would use GRS
      crossRegionRestore: 'Disabled'
    }
    securitySettings: {
      // Soft delete is ON by default in production. It is switched off here only
      // so the lab can be torn down the same day without a 14-day wait.
      softDeleteSettings: {
        softDeleteState: 'Disabled'
        softDeleteRetentionPeriodInDays: 14
      }
      immutabilitySettings: {
        state: 'Disabled'
      }
    }
  }
}

resource dailyPolicy 'Microsoft.RecoveryServices/vaults/backupPolicies@2024-04-01' = {
  parent: vault
  name: 'policy-daily-7d'
  properties: {
    backupManagementType: 'AzureIaasVM'
    policyType: 'V2'
    instantRpRetentionRangeInDays: 2
    timeZone: 'GMT Standard Time'
    schedulePolicy: {
      schedulePolicyType: 'SimpleSchedulePolicyV2'
      scheduleRunFrequency: 'Daily'
      dailySchedule: {
        scheduleRunTimes: [
          '2026-01-01T02:00:00Z'
        ]
      }
    }
    retentionPolicy: {
      retentionPolicyType: 'LongTermRetentionPolicy'
      dailySchedule: {
        retentionTimes: [
          '2026-01-01T02:00:00Z'
        ]
        retentionDuration: {
          count: 7
          durationType: 'Days'
        }
      }
    }
  }
}

var containerName = 'iaasvmcontainer;iaasvmcontainerv2;${vmResourceGroupName};${vmName}'
var protectedItemName = 'vm;iaasvmcontainerv2;${vmResourceGroupName};${vmName}'

resource protectedVm 'Microsoft.RecoveryServices/vaults/backupFabrics/protectionContainers/protectedItems@2024-04-01' = {
  name: '${vault.name}/Azure/${containerName}/${protectedItemName}'
  properties: {
    protectedItemType: 'Microsoft.Compute/virtualMachines'
    policyId: dailyPolicy.id
    sourceResourceId: vmId
  }
}

resource vaultDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-to-law'
  scope: vault
  properties: {
    workspaceId: workspaceId
    logAnalyticsDestinationType: 'Dedicated'
    logs: [
      {
        categoryGroup: 'allLogs'
        enabled: true
      }
    ]
  }
}

output vaultName string = vault.name
