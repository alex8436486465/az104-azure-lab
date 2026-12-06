// Assigns a role to an Entra ID group at resource-group scope.
param roleDefinitionId string
param principalId string

resource assignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(resourceGroup().id, roleDefinitionId, principalId)
  properties: {
    roleDefinitionId: roleDefinitionId
    principalId: principalId
    principalType: 'Group'
    description: 'AZ-104 lab: operators can start/stop compute in this resource group only.'
  }
}
