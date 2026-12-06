# AZ-104 Hub-and-Spoke Lab (Bicep)

A small but complete Azure environment, deployed entirely as code, that exercises **every skill area of the Microsoft AZ-104: Azure Administrator exam**: identity and governance, storage, compute, networking, and monitoring and backup.

One command deploys it, one checks it, and one removes it. Each resource carries a comment explaining which exam objective it demonstrates.

![Bicep validation](https://github.com/alex8436486465/az104-azure-lab/actions/workflows/validate.yml/badge.svg)

---

## Architecture

```mermaid
flowchart LR
    internet((Internet)) -->|HTTP 80| pip[Public IP + DNS label]
    pip --> lb[Standard Load Balancer<br/>health probe · outbound rule]

    subgraph sub[Subscription]
      direction LR
      subgraph rgnet[rg-az104-network  🔒 CanNotDelete]
        subgraph hub[vnet-hub 10.0.0.0/16]
          bas[AzureBastionSubnet<br/>optional Bastion]
          shared[snet-shared<br/>NVA placeholder 10.0.2.4]
        end
        subgraph spoke[vnet-spoke 10.1.0.0/16]
          web[snet-web<br/>NSG + asg-web]
          app[snet-app<br/>NSG + asg-app + UDR<br/>service endpoint]
          pe[snet-pe<br/>NSG on private endpoints]
        end
        hub <-->|VNet peering| spoke
        dns[(Private DNS<br/>privatelink.blob)]
      end

      subgraph rgcomp[rg-az104-compute]
        vmss[VM Scale Set + autoscale<br/>nginx · Trusted Launch]
        vm[vm-app01<br/>managed identity · data disk<br/>AMA · auto-shutdown]
        asp[App Service F1<br/>optional]
      end

      subgraph rgst[rg-az104-storage]
        sa[(StorageV2<br/>firewall Deny · no shared keys<br/>versioning · lifecycle · Files)]
      end

      subgraph rgops[rg-az104-ops]
        law[(Log Analytics)]
        rsv[Recovery Services vault]
        ag[Action group + alerts]
        dcr[Data Collection Rule]
      end
    end

    lb --> vmss
    vmss -.-> web
    vm -.-> app
    vm -->|Entra ID token<br/>over Private Link| pe --> sa
    rsv -->|daily backup| vm
    dcr --> vm
    vmss & vm & sa & lb -. diagnostics .-> law
    ag -. email .-> owner((Lab owner))
```

## What it demonstrates (AZ-104 skills map)

| Exam domain (weight) | What is in this repo | Where |
|---|---|---|
| **Manage Azure identities and governance** (20–25%) | Custom RBAC role with least-privilege actions, assigned to an Entra ID group at RG scope · Azure Policy: *Allowed locations* (Deny), *Allowed VM sizes* (Deny), *Inherit tag from RG* (Modify, with a managed identity and Tag Contributor role) · `CanNotDelete` resource lock · consistent tagging · Cost Management budget with actual and forecast alerts · RG-per-workload layout | [`modules/governance`](infra/modules/governance) |
| **Implement and manage storage** (15–20%) | StorageV2 LRS, TLS 1.2, no public blob access · **shared-key auth disabled** (Entra ID only) · firewall default-deny plus a VNet rule (service endpoint) · **Private Endpoint** with a private DNS zone · blob versioning, change feed, blob/container soft delete · lifecycle rules (Cool → Archive → Delete, old-version cleanup) · Azure Files share | [`modules/storage`](infra/modules/storage) |
| **Deploy and manage Azure compute resources** (20–25%) | VM Scale Set (Uniform) with cloud-init and **CPU autoscale** · standalone VM with a **system-assigned managed identity**, a data disk (partitioned and mounted by cloud-init), Trusted Launch, boot diagnostics, Update Manager assessment and auto-shutdown · App Service (Linux, HTTPS-only, FTPS off, managed identity) | [`modules/compute`](infra/modules/compute) |
| **Implement and manage virtual networking** (15–20%) | Hub-and-spoke VNets with **bidirectional peering** · subnet address planning · **NSGs with Application Security Groups** · NSG on private-endpoint subnet · **user-defined route** to a hub NVA · Standard public **Load Balancer** (probe, rule, explicit outbound rule) · private DNS zone linked to both VNets · optional **Azure Bastion** · explicit `defaultOutboundAccess` | [`modules/network`](infra/modules/network), [`compute.bicep`](infra/modules/compute/compute.bicep) |
| **Monitor and maintain Azure resources** (10–15%) | Log Analytics with a daily cap · diagnostic settings on NSGs, LB, blob, vault, web app and the **subscription Activity Log** · Azure Monitor Agent + **Data Collection Rule** · metric alerts (VMSS CPU, VM availability, LB health probe) · activity-log alerts (lock deleted, Service Health) · action group · **Recovery Services vault** with an Enhanced (V2) daily policy protecting the VM | [`modules/monitor`](infra/modules/monitor) |

A longer write-up of each objective and the design decisions is in [docs/skills-map.md](docs/skills-map.md).

## Screenshots

These were taken from the live deployment.

**End-to-end verification**: `verify.ps1` runs 19 checks against the running environment, one or more for each exam area.

![verify.ps1 output: 19 passed, 0 failed](docs/images/verify-output.png)

**Networking**: the network resource group in the portal's resource visualizer, showing the hub and spoke VNets, the NSGs and the ASGs they reference, the route table and the private DNS zone.

![Resource visualizer of the network resource group](docs/images/portal-network-visualizer.png)

<details>
<summary>Network resource group resource list</summary>

![rg-az104-network resources](docs/images/portal-network-rg.png)

</details>

**Governance**: Azure Policy compliance for the compute resource group. All 5 assignments are compliant.

![Policy compliance for rg-az104-compute](docs/images/portal-policy-compliance.png)

**Backup**: the app VM is protected in the Recovery Services vault by the Enhanced `policy-daily-7d` policy, and its backup pre-check passed.

![Recovery Services vault backup items](docs/images/portal-backup-items.png)

**Web tier**: the page served through the Standard Load Balancer by a scale-set instance.

![Web tier served through the load balancer](docs/images/web-tier.png)

## Repository layout

```
infra/
  main.bicep                 subscription-scope entry point (creates 4 resource groups)
  modules/
    governance/              rbac, policy, lock, budget
    network/                 hub-spoke, NSG/ASG, UDR, peering, private DNS, Bastion
    storage/                 storage account, private endpoint, lifecycle, RBAC
    compute/                 load balancer, VMSS + autoscale, VM, App Service, cloud-init
    monitor/                 Log Analytics, DCR, alerts, Recovery Services vault
scripts/
  deploy.ps1                 registers providers, creates SSH key, deploys
  verify.ps1                 end-to-end checks, one per exam area
  lab-power.ps1              start/deallocate VMs to save money
  destroy.ps1                removes everything, including subscription-level items
.github/workflows/validate.yml   bicep build + lint on every push
```

## Deploy

Prerequisites: Azure CLI 2.60+ (includes Bicep), PowerShell 7, and an account with **Owner** on a subscription (needed for policy and role assignments).

```powershell
az login
./scripts/deploy.ps1 -CreateOperatorGroup        # 10–15 minutes
./scripts/verify.ps1
```

Useful switches for `deploy.ps1`:

| Switch | Effect |
|---|---|
| `-WhatIf` | Run `az deployment sub what-if` instead of deploying |
| `-CreateOperatorGroup` | Create an Entra ID group and assign it the custom role |
| `-DeployBastion` | Add Azure Bastion (Basic) to the hub. Costs about £110/month, so it is off by default |
| `-DeployAppService` | Add a Free (F1) Linux App Service. Many subscriptions start with 0 F1 quota, so request it first |
| `-VmssInstanceCount 2` | Start the scale set with more instances |
| `-Location westeurope` | Deploy to another region |

## Verify

`verify.ps1` runs real checks against the live environment. Among them:

- The **policy denies** a `Standard_D16s_v5` VM (a validate-only call, so nothing is created).
- Requests from your PC to the storage account are **refused by the firewall**.
- From inside the VNet, the VM's **managed identity** gets a token from IMDS. The storage hostname resolves to the **private endpoint (10.1.3.x)**, and a blob upload returns `201`. No keys or SAS tokens are used.
- The data disk is mounted at `/data`, and the internal app tier is serving on `:8080`.
- The hub ↔ spoke peering is `Connected`, the UDR is in place, and the backup item and DCR association exist.

## Cost

The lab uses the smallest options that still show each feature: B-series `Standard_B2ats_v2` VMs (eligible for Azure free-account hours), LRS storage, an F1 App Service plan and a 1 GB/day Log Analytics cap.

| While running | Approx. £/month |
|---|---|
| 2 × B2ats_v2 VMs (1 scale-set instance + app VM) | ~12 |
| Standard LB + public IP | ~18 |
| Private endpoint, disks, backup, logs | ~8 |
| **Total** | **≈ £40** (less with free-account hours) |

To keep it cheap:

- `./scripts/lab-power.ps1 -Action Stop` deallocates the VMs. Deallocated VMs only pay for their disks.
- The app VM shuts itself down at 19:00 UK time every day.
- When you are done, run `./scripts/destroy.ps1`.

## Tear down

```powershell
./scripts/destroy.ps1
```

The script does the following, in order:

1. Removes the resource lock.
2. Stops backup and deletes the recovery points. Vault soft delete is disabled in this lab so the vault can be removed the same day.
3. Deletes the four resource groups.
4. Removes the subscription-level items: the custom role, the budget and the Activity Log diagnostic setting.

## Design notes

- **Policies are assigned per resource group, not to the subscription**, so the lab never affects other workloads in the same subscription.
- **No VM has a public IP.** Inbound web traffic goes through the load balancer, and admin access is through Bastion or `az vm run-command`.
- **The web subnet has no default outbound access.** Its outbound traffic goes through the load balancer's outbound rule (SNAT), in line with Azure retiring default outbound access. The app subnet keeps implicit outbound only as a lab shortcut. Production would use a NAT Gateway or Azure Firewall.
- **Secrets never reach the repo.** The SSH key is generated in `~/.ssh/az104lab`, and the alert email defaults to the signed-in account and is passed at deploy time.
