// Free-tier Linux App Service with a managed identity and diagnostics.
// AZ-104: "Create and configure Azure App Service" — plans, runtime stacks,
// HTTPS-only / TLS settings, managed identity, diagnostic logs.
// (Deployment slots and autoscale need Standard tier or above; see README.)
param location string
param prefix string
param tags object
param workspaceId string

resource plan 'Microsoft.Web/serverfarms@2023-12-01' = {
  name: 'asp-${prefix}-lab'
  location: location
  tags: tags
  kind: 'linux'
  sku: {
    name: 'F1'
    tier: 'Free'
  }
  properties: {
    reserved: true // required for Linux plans
  }
}

resource site 'Microsoft.Web/sites@2023-12-01' = {
  name: 'app-${prefix}-${uniqueString(resourceGroup().id)}'
  location: location
  tags: tags
  kind: 'app,linux'
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    clientAffinityEnabled: false
    siteConfig: {
      linuxFxVersion: 'NODE|20-lts'
      minTlsVersion: '1.2'
      ftpsState: 'Disabled'
      http20Enabled: true
      alwaysOn: false // not available on Free tier
      appSettings: [
        {
          name: 'LAB_ENVIRONMENT'
          value: 'az104'
        }
      ]
    }
  }
}

resource siteDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-to-law'
  scope: site
  properties: {
    workspaceId: workspaceId
    logs: [
      {
        category: 'AppServiceHTTPLogs'
        enabled: true
      }
      {
        category: 'AppServicePlatformLogs'
        enabled: true
      }
    ]
  }
}

output url string = 'https://${site.properties.defaultHostName}'
output siteName string = site.name
