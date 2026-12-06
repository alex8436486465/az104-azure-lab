// Custom RBAC role (least privilege) + optional assignment to an Entra ID group.
// AZ-104: "Manage access to Azure resources" — custom roles, assignable scopes,
// role assignments at resource-group scope.
targetScope = 'subscription'

param prefix string
param operatorGroupObjectId string
param computeResourceGroupName string

var roleName = '${toUpper(prefix)} Lab VM Operator'

resource vmOperatorRole 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: guid(subscription().id, prefix, 'vm-operator-role')
  properties: {
    roleName: roleName
    description: 'Can view, start, restart and deallocate VMs and scale sets, and read their networking and monitoring data. Cannot create, delete or resize anything.'
    type: 'CustomRole'
    assignableScopes: [
      subscription().id
    ]
    permissions: [
      {
        actions: [
          'Microsoft.Resources/subscriptions/resourceGroups/read'
          'Microsoft.Compute/virtualMachines/read'
          'Microsoft.Compute/virtualMachines/instanceView/read'
          'Microsoft.Compute/virtualMachines/start/action'
          'Microsoft.Compute/virtualMachines/restart/action'
          'Microsoft.Compute/virtualMachines/deallocate/action'
          'Microsoft.Compute/virtualMachineScaleSets/read'
          'Microsoft.Compute/virtualMachineScaleSets/instanceView/read'
          'Microsoft.Compute/virtualMachineScaleSets/virtualMachines/read'
          'Microsoft.Compute/virtualMachineScaleSets/start/action'
          'Microsoft.Compute/virtualMachineScaleSets/restart/action'
          'Microsoft.Network/networkInterfaces/read'
          'Microsoft.Network/loadBalancers/read'
          'Microsoft.Network/publicIPAddresses/read'
          'Microsoft.Insights/metrics/read'
          'Microsoft.Insights/alertRules/read'
        ]
        notActions: []
        dataActions: []
        notDataActions: []
      }
    ]
  }
}

module assignment 'rbac-assignment.bicep' = if (!empty(operatorGroupObjectId)) {
  name: 'governance-rbac-assignment'
  scope: resourceGroup(computeResourceGroupName)
  params: {
    roleDefinitionId: vmOperatorRole.id
    principalId: operatorGroupObjectId
  }
}

output roleName string = roleName
output roleDefinitionId string = vmOperatorRole.id
