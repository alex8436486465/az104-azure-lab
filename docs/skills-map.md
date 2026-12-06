# AZ-104 skills map

How each part of this repository maps to the [AZ-104 study guide](https://learn.microsoft.com/credentials/certifications/resources/study-guides/az-104), and why it was built that way.

## 1. Manage Azure identities and governance

| Objective | Implementation |
|---|---|
| Create and manage custom roles | `governance/rbac.bicep`: *AZ104 Lab VM Operator* can read, start, restart and deallocate VMs and scale sets, but has no write or delete. Its assignable scope is the subscription. |
| Assign roles at different scopes | The custom role is assigned to an Entra ID **group** at the compute **RG** scope. *Storage Blob Data Contributor* is assigned to a **managed identity** at the **storage account** scope. *Tag Contributor* is assigned to a **policy identity** at RG scope. |
| Manage Entra ID groups | `deploy.ps1 -CreateOperatorGroup` creates the security group that receives the role. |
| Implement Azure Policy | `governance/policy.bicep` assigns three built-in definitions: *Allowed locations* (Deny), *Allowed virtual machine size SKUs* (Deny) and *Inherit a tag from the resource group if missing* (Modify), each with custom non-compliance messages. |
| Configure resource locks | `governance/lock.bicep` puts a `CanNotDelete` lock on the network RG. An activity-log alert fires if anyone deletes a lock. |
| Apply and manage tags | A shared tag object is applied to every resource. The Modify policy back-fills any tag that is missing. |
| Manage costs | `governance/budget.bicep` creates a monthly budget filtered to the lab RGs, with 50% and 90% actual alerts and a 100% forecast alert. |
| Manage subscriptions and resource groups | `main.bicep` is a **subscription-scope** deployment that creates four RGs by lifecycle and ownership: ops, network, storage and compute. |

## 2. Implement and manage storage

| Objective | Implementation |
|---|---|
| Configure storage account settings | StorageV2, LRS, Hot tier, TLS 1.2 minimum, HTTPS only, anonymous blob access off. |
| Configure Azure Storage firewalls and virtual networks | `defaultAction: Deny`, with a VNet rule for `snet-app` (which has the `Microsoft.Storage` service endpoint). Trusted Azure services are allowed to bypass it. |
| Configure Private Endpoints | A blob private endpoint in `snet-pe`, registered in `privatelink.blob.core.windows.net`, which is linked to both VNets. |
| Configure identity-based access | `allowSharedKeyAccess: false`, so account keys and SAS are disabled. The VM's managed identity has *Storage Blob Data Contributor*. |
| Configure blob versioning, soft delete and lifecycle | Versioning and change feed on. Blob and container soft delete for 7 days. Lifecycle moves `logs/` to Cool after 30 days, Archive after 90 and deletes after 365. Old versions are deleted after 30 days. |
| Create and configure Azure Files | A `teamshare` share (5 GiB, transaction optimized) with share soft delete. |

## 3. Deploy and manage Azure compute resources

| Objective | Implementation |
|---|---|
| Automate deployment with ARM/Bicep | Everything in `infra/`. The modules are composed across scopes (subscription → RG → resource). |
| Create and configure VMs | The app VM uses Trusted Launch (Secure Boot + vTPM), SSH keys only, boot diagnostics and Update Manager periodic assessment. |
| Manage VM disks | A 4 GiB data disk at LUN 0, partitioned, formatted and mounted at `/data` by cloud-init. Disks and the NIC are deleted with the VM (`deleteOption: Delete`). |
| Deploy and configure scale sets | A Uniform scale set behind the load balancer, with automatic upgrade policy and an ASG on its NICs. |
| Configure autoscale | Scale out by 1 when average CPU is above 70% for 5 minutes. Scale in by 1 when it is below 25% for 10 minutes. Min 1, max instances + 1. |
| Managed identities | A system-assigned identity on the VM and the web app. |
| Create and configure App Service | A Linux F1 plan and web app (Node 20) with HTTPS only, FTPS disabled, TLS 1.2 and HTTP and platform logs sent to Log Analytics. |
| VM availability and cost | An auto-shutdown schedule, plus `lab-power.ps1` to deallocate and start the VMs. |

## 4. Implement and manage virtual networking

| Objective | Implementation |
|---|---|
| Create and configure VNets and subnets | The hub is 10.0.0.0/16 and the spoke is 10.1.0.0/16, split into web, app and private-endpoint subnets. 10.2.0.0/16 is reserved for a simulated on-premises network. |
| Configure VNet peering | Peerings in both directions with forwarded traffic allowed (needed for the NVA pattern). |
| Configure user-defined routes | `rt-az104-spoke-app` sends 10.2.0.0/16 to a hub NVA at 10.0.2.4 and disables BGP route propagation. |
| Create and configure NSGs and ASGs | NSG rules target **ASGs** rather than IP addresses: Internet → asg-web:80, asg-web → asg-app:8080, asg-app → private endpoint:443. SSH is allowed only from the Bastion subnet, followed by an explicit deny-all. |
| Evaluate effective security rules | Network policies are enabled on the PE subnet, so its NSG applies to private endpoints too. |
| Configure Azure Bastion | Optional Basic Bastion in `AzureBastionSubnet` (`-DeployBastion`). |
| Configure Azure DNS | A private DNS zone with VNet links for Private Link name resolution. |
| Configure load balancing | A Standard public LB with an HTTP health probe, a load-balancing rule with SNAT disabled, and an explicit **outbound rule**. The web subnet has `defaultOutboundAccess: false`. |

## 5. Monitor and maintain Azure resources

| Objective | Implementation |
|---|---|
| Configure Log Analytics | A PerGB2018 workspace with 30-day retention and a 1 GB/day cap. |
| Configure diagnostic settings | NSGs, LB metrics, blob audit logs and transactions, the vault (resource-specific tables), the web app and the **subscription Activity Log**. |
| Configure Azure Monitor Agent and DCRs | AMA extension on the VM, plus a DCR collecting syslog (warning and above) and CPU, memory, disk and network counters. |
| Configure alerts and action groups | Metric alerts for VMSS CPU, VM availability and LB probe health. Activity-log alerts for lock deletion and Service Health. An email action group using the common alert schema. |
| Configure Azure Backup | A Recovery Services vault (LRS, cross-region restore off) with an **Enhanced (V2)** policy. This is required for Trusted Launch VMs. Daily at 02:00 with 7-day retention and 2-day instant restore. |
| Perform backup and restore | `az backup protection backup-now` triggers an on-demand backup, and the portal **Restore VM** or **File Recovery** options restore it. |
