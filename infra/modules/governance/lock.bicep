// Resource lock on a whole resource group.
// AZ-104: "Manage resource locks" — CanNotDelete still allows changes, but
// blocks deletes of the RG and everything inside it until the lock is removed.
param lockName string

resource lock 'Microsoft.Authorization/locks@2020-05-01' = {
  name: lockName
  properties: {
    level: 'CanNotDelete'
    notes: 'Protects the hub-spoke network. Remove this lock before tearing down the lab (scripts/destroy.ps1 does this).'
  }
}
