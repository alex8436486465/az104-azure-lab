// Hub-and-spoke virtual networks.
// AZ-104: "Implement and manage virtual networking" + "Configure secure access"
//   - VNets/subnets and address planning
//   - Bidirectional VNet peering
//   - NSGs with Application Security Groups
//   - User-defined routes (route table)
//   - Private DNS zone for Private Link, linked to both VNets
//   - Optional Azure Bastion in the hub
param location string
param prefix string
param tags object
param workspaceId string
param deployBastion bool

// ---------------------------------------------------------------------------
// Address plan
//   hub    10.0.0.0/16  AzureBastionSubnet 10.0.1.0/26, snet-shared 10.0.2.0/24
//   spoke  10.1.0.0/16  snet-web 10.1.1.0/24, snet-app 10.1.2.0/24, snet-pe 10.1.3.0/24
//   10.2.0.0/16 is reserved for a simulated "on-premises" network (UDR target)
// ---------------------------------------------------------------------------
var hubAddress = '10.0.0.0/16'
var spokeAddress = '10.1.0.0/16'
var bastionSubnetPrefix = '10.0.1.0/26'
var nvaIp = '10.0.2.4' // placeholder network virtual appliance in the hub

// ---------------------------------------------------------------------------
// Application security groups — NSG rules target roles, not IP addresses
// ---------------------------------------------------------------------------
resource asgWeb 'Microsoft.Network/applicationSecurityGroups@2024-05-01' = {
  name: 'asg-${prefix}-web'
  location: location
  tags: tags
}

resource asgApp 'Microsoft.Network/applicationSecurityGroups@2024-05-01' = {
  name: 'asg-${prefix}-app'
  location: location
  tags: tags
}

// ---------------------------------------------------------------------------
// Network security groups
// ---------------------------------------------------------------------------
resource nsgWeb 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-${prefix}-web'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Allow-HTTP-Internet-to-Web'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: 'Internet'
          sourcePortRange: '*'
          destinationApplicationSecurityGroups: [
            {
              id: asgWeb.id
            }
          ]
          destinationPortRange: '80'
        }
      }
      {
        name: 'Allow-LB-HealthProbe'
        properties: {
          priority: 110
          direction: 'Inbound'
          access: 'Allow'
          protocol: '*'
          sourceAddressPrefix: 'AzureLoadBalancer'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
        }
      }
      {
        name: 'Allow-SSH-from-Bastion'
        properties: {
          priority: 120
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: bastionSubnetPrefix
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '22'
        }
      }
      {
        name: 'Deny-All-Other-Inbound'
        properties: {
          priority: 4000
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
        }
      }
    ]
  }
}

resource nsgApp 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-${prefix}-app'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Allow-HTTP-Web-to-App'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceApplicationSecurityGroups: [
            {
              id: asgWeb.id
            }
          ]
          sourcePortRange: '*'
          destinationApplicationSecurityGroups: [
            {
              id: asgApp.id
            }
          ]
          destinationPortRange: '8080'
        }
      }
      {
        name: 'Allow-SSH-from-Bastion'
        properties: {
          priority: 110
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: bastionSubnetPrefix
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '22'
        }
      }
      {
        name: 'Deny-All-Other-Inbound'
        properties: {
          priority: 4000
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
        }
      }
    ]
  }
}

resource nsgPe 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-${prefix}-pe'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Allow-HTTPS-from-App'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceApplicationSecurityGroups: [
            {
              id: asgApp.id
            }
          ]
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '443'
        }
      }
      {
        name: 'Deny-All-Other-Inbound'
        properties: {
          priority: 4000
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
        }
      }
    ]
  }
}

resource nsgShared 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-${prefix}-shared'
  location: location
  tags: tags
}

// NSG diagnostics -> Log Analytics
var nsgDiagProperties = {
  workspaceId: workspaceId
  logs: [
    {
      categoryGroup: 'allLogs'
      enabled: true
    }
  ]
}

resource nsgWebDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-to-law'
  scope: nsgWeb
  properties: nsgDiagProperties
}

resource nsgAppDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-to-law'
  scope: nsgApp
  properties: nsgDiagProperties
}

resource nsgPeDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-to-law'
  scope: nsgPe
  properties: nsgDiagProperties
}

resource nsgSharedDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-to-law'
  scope: nsgShared
  properties: nsgDiagProperties
}

// ---------------------------------------------------------------------------
// Route table: send "on-premises" traffic through the hub NVA
// ---------------------------------------------------------------------------
resource routeTable 'Microsoft.Network/routeTables@2024-05-01' = {
  name: 'rt-${prefix}-spoke-app'
  location: location
  tags: tags
  properties: {
    disableBgpRoutePropagation: true
    routes: [
      {
        name: 'to-onprem-via-hub-nva'
        properties: {
          addressPrefix: '10.2.0.0/16'
          nextHopType: 'VirtualAppliance'
          nextHopIpAddress: nvaIp
        }
      }
    ]
  }
}

// ---------------------------------------------------------------------------
// Virtual networks
// ---------------------------------------------------------------------------
resource hubVnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: 'vnet-${prefix}-hub'
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        hubAddress
      ]
    }
    subnets: [
      {
        name: 'AzureBastionSubnet' // exact name required by Azure Bastion
        properties: {
          addressPrefix: bastionSubnetPrefix
        }
      }
      {
        name: 'snet-shared'
        properties: {
          addressPrefix: '10.0.2.0/24'
          networkSecurityGroup: {
            id: nsgShared.id
          }
        }
      }
    ]
  }
}

resource spokeVnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: 'vnet-${prefix}-spoke'
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        spokeAddress
      ]
    }
    subnets: [
      {
        name: 'snet-web'
        properties: {
          addressPrefix: '10.1.1.0/24'
          networkSecurityGroup: {
            id: nsgWeb.id
          }
          // Outbound for the scale set comes from the load balancer's outbound rule.
          defaultOutboundAccess: false
        }
      }
      {
        name: 'snet-app'
        properties: {
          addressPrefix: '10.1.2.0/24'
          networkSecurityGroup: {
            id: nsgApp.id
          }
          routeTable: {
            id: routeTable.id
          }
          // Service endpoint lets the storage firewall allow this subnet specifically.
          serviceEndpoints: [
            {
              service: 'Microsoft.Storage'
            }
          ]
          // Lab shortcut: implicit outbound so the VM agent / AMA can reach Azure.
          // Production would use a NAT Gateway or Azure Firewall instead.
          defaultOutboundAccess: true
        }
      }
      {
        name: 'snet-pe'
        properties: {
          addressPrefix: '10.1.3.0/24'
          networkSecurityGroup: {
            id: nsgPe.id
          }
          privateEndpointNetworkPolicies: 'Enabled' // apply NSG rules to private endpoints
          defaultOutboundAccess: false
        }
      }
    ]
  }
}

// ---------------------------------------------------------------------------
// Peering (must be created in both directions)
// ---------------------------------------------------------------------------
resource hubToSpoke 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-05-01' = {
  parent: hubVnet
  name: 'peer-hub-to-spoke'
  properties: {
    remoteVirtualNetwork: {
      id: spokeVnet.id
    }
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: true
    allowGatewayTransit: false
    useRemoteGateways: false
  }
}

resource spokeToHub 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-05-01' = {
  parent: spokeVnet
  name: 'peer-spoke-to-hub'
  properties: {
    remoteVirtualNetwork: {
      id: hubVnet.id
    }
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: true
    allowGatewayTransit: false
    useRemoteGateways: false
  }
}

// ---------------------------------------------------------------------------
// Private DNS zone for blob Private Link, linked to both VNets
// ---------------------------------------------------------------------------
resource blobDnsZone 'Microsoft.Network/privateDnsZones@2024-06-01' = {
  name: 'privatelink.blob.${environment().suffixes.storage}'
  location: 'global'
  tags: tags
}

resource blobDnsLinkHub 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2024-06-01' = {
  parent: blobDnsZone
  name: 'link-hub'
  location: 'global'
  tags: tags
  properties: {
    registrationEnabled: false
    virtualNetwork: {
      id: hubVnet.id
    }
  }
}

resource blobDnsLinkSpoke 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2024-06-01' = {
  parent: blobDnsZone
  name: 'link-spoke'
  location: 'global'
  tags: tags
  properties: {
    registrationEnabled: false
    virtualNetwork: {
      id: spokeVnet.id
    }
  }
}

// ---------------------------------------------------------------------------
// Optional: Azure Bastion (Basic) for browser-based SSH with no public IPs on VMs
// ---------------------------------------------------------------------------
resource bastionPip 'Microsoft.Network/publicIPAddresses@2024-05-01' = if (deployBastion) {
  name: 'pip-${prefix}-bastion'
  location: location
  tags: tags
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
  }
}

resource bastion 'Microsoft.Network/bastionHosts@2024-05-01' = if (deployBastion) {
  name: 'bas-${prefix}-hub'
  location: location
  tags: tags
  sku: {
    name: 'Basic'
  }
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig'
        properties: {
          subnet: {
            id: '${hubVnet.id}/subnets/AzureBastionSubnet'
          }
          publicIPAddress: {
            id: bastionPip.id
          }
        }
      }
    ]
  }
}

output hubVnetId string = hubVnet.id
output spokeVnetId string = spokeVnet.id
output webSubnetId string = '${spokeVnet.id}/subnets/snet-web'
output appSubnetId string = '${spokeVnet.id}/subnets/snet-app'
output peSubnetId string = '${spokeVnet.id}/subnets/snet-pe'
output webAsgId string = asgWeb.id
output appAsgId string = asgApp.id
output blobPrivateDnsZoneId string = blobDnsZone.id
