// Route the subscription Activity Log to Log Analytics.
// AZ-104: "Configure diagnostic settings" at subscription scope.
targetScope = 'subscription'

param prefix string
param workspaceId string

resource activityLogDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-${prefix}-activitylog'
  properties: {
    workspaceId: workspaceId
    logs: [
      for category in [
        'Administrative'
        'Security'
        'Policy'
        'Alert'
        'ServiceHealth'
        'ResourceHealth'
      ]: {
        category: category
        enabled: true
      }
    ]
  }
}
