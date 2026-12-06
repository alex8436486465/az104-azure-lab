// Azure Policy assignments at resource-group scope.
// AZ-104: "Implement and manage Azure Policy" — built-in definitions, parameters,
// Deny vs Modify effects, remediation identities.
//
// Assigned per resource group (not subscription) so the lab never affects
// anything else that lives in the same subscription.

param location string

@description('VM sizes allowed in this RG. Empty = do not assign the VM size policy.')
param allowedVmSizes array

// Built-in policy definition IDs
var allowedLocationsDef = '/providers/Microsoft.Authorization/policyDefinitions/e56962a6-4747-49cd-b67b-bf8b01975c4c'
var inheritTagDef = '/providers/Microsoft.Authorization/policyDefinitions/ea3f2387-9b95-492a-a190-fcdc54f7b070'
var allowedVmSkusDef = '/providers/Microsoft.Authorization/policyDefinitions/cccc23c7-8427-4f53-ad12-b6a63eb452b3'

// Built-in role required by the Modify effect to write tags
var tagContributorRoleId = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '4a9ae827-6dc8-4573-8ac7-8239d42aa03f')

// Deny: resources may only be created in the lab region (global resources are exempt by the definition).
resource allowedLocations 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: 'allowed-locations'
  properties: {
    displayName: 'AZ-104 lab: allowed locations (${location})'
    policyDefinitionId: allowedLocationsDef
    enforcementMode: 'Default'
    parameters: {
      listOfAllowedLocations: {
        value: [
          location
        ]
      }
    }
    nonComplianceMessages: [
      {
        message: 'Lab resources must be deployed to ${location}.'
      }
    ]
  }
}

// Modify: copy tags from the resource group onto every resource that is missing them.
var inheritedTags = [
  'project'
  'environment'
  'costCenter'
]

resource inheritTags 'Microsoft.Authorization/policyAssignments@2024-04-01' = [
  for tagName in inheritedTags: {
    name: 'inherit-tag-${toLower(tagName)}'
    location: location
    identity: {
      type: 'SystemAssigned'
    }
    properties: {
      displayName: 'AZ-104 lab: inherit "${tagName}" tag from resource group'
      policyDefinitionId: inheritTagDef
      parameters: {
        tagName: {
          value: tagName
        }
      }
    }
  }
]

// The Modify effect needs its managed identity to hold Tag Contributor on the scope.
resource inheritTagsRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = [
  for (tagName, i) in inheritedTags: {
    name: guid(resourceGroup().id, 'inherit-tag', tagName)
    properties: {
      roleDefinitionId: tagContributorRoleId
      principalId: inheritTags[i].identity.principalId
      principalType: 'ServicePrincipal'
    }
  }
]

// Deny: only cheap burstable VM sizes are allowed.
resource allowedVmSkus 'Microsoft.Authorization/policyAssignments@2024-04-01' = if (!empty(allowedVmSizes)) {
  name: 'allowed-vm-skus'
  properties: {
    displayName: 'AZ-104 lab: allowed VM sizes'
    policyDefinitionId: allowedVmSkusDef
    parameters: {
      listOfAllowedSKUs: {
        value: allowedVmSizes
      }
    }
    nonComplianceMessages: [
      {
        message: 'Only small burstable VM sizes are allowed in the lab: ${join(allowedVmSizes, ', ')}.'
      }
    ]
  }
}
