# gcp/vpc-network

One custom-mode VPC network with its subnets, optional Cloud NAT through a reserved static address,
and optional private services access for managed databases. Subnet ranges can be fixed blocks or
sizes that Google allocates from a pool, so no one hand-plans CIDRs. It creates no firewall rules. It follows
[the module standard](../../../docs/spec/module-standard.md).

```hcl
module "network" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/vpc-network?ref=gcp-vpc-network-v0.1.0"

  context    = local.context # tenant, environment, component, repo from the root
  name       = "main"        # network: <tenant>-<environment>-<component>-main
  project_id = var.project_id

  subnets = {
    gke = {
      region           = var.region
      cidr             = "/20" # a size: allocated from ip_allocation.pool
      secondary_ranges = { pods = "/16", services = "/20" }
    }
  }
  ip_allocation = { pool = "10.0.0.0/12" } # one block per network

  nat                     = { enabled = true, region = var.region }
  private_services_access = { enabled = true }
}
```

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Subnet mode | custom: no automatic subnets | none |
| Subnets | none | `subnets = { <key> = { region, cidr, secondary_ranges } }`, named `<network>-<key>` |
| Subnet ranges | as given | each `cidr` or secondary range is a fixed block (`10.10.0.0/20`) or a size (`/20`) allocated from `ip_allocation.pool` |
| Allocation pool | `10.0.0.0/8`, nothing excluded | `ip_allocation = { pool = "10.16.0.0/12", exclude = ["10.200.0.0/16"] }` |
| Private Google Access | on for every subnet | none |
| Flow logs | on, 10% sampled, aggregated every 10 minutes | `flow_logs_sampling` per subnet (0-1); `0` turns them off for that subnet |
| Routing | regional | `routing_mode = "GLOBAL"` |
| Ingress firewall rules | none created; Google Cloud denies ingress by default | open paths in the root with a firewall rule per path |
| Cloud NAT | off (billed hourly, MS-14.2) | `nat = { enabled = true, region = "us-east1" }`: one reserved static address, every subnet range in that region, errors logged. `static_address = false` for automatic addresses |
| NAT ports per VM | dynamic: 64 to start, grown on demand to 4096 (endpoint-independent mapping off) | `nat.min_ports_per_vm` and `nat.max_ports_per_vm` (powers of two); `nat.dynamic_port_allocation = false` for a fixed `min_ports_per_vm` |
| Private services access | off | `private_services_access = { enabled = true }`: a /20 internal range peered with service networking. `prefix_length` 16-24 |
| Deletion | `deletion_policy = "PREVENT"` on the network, subnets, NAT address and private services range and connection | `deletion_protection = { enabled = false }` for scratch environments; the peering is then removed on destroy |

## IP allocation

A size such as `/20` creates a Google [internal range](https://cloud.google.com/vpc/docs/internal-ranges)
that finds a free block of that size in `ip_allocation.pool` (strategy `FIRST_SMALLEST_FITTING`),
and the subnet or secondary range takes its block from it. Internal ranges never overlap within the
network, and every fixed block in `var.subnets` is excluded from the search, so mixing fixed and sized
ranges is safe. Each range is named `<network>-<subnet>` or `<network>-<subnet>-<range>` and is
deletion-protected; `subnet_cidrs` reports the blocks allocated.

Allocation is per network. Networks that peer, or that connect to on-premises, need disjoint pools
(one `/12` per network is a simple plan) or the other side's blocks in `ip_allocation.exclude`.

Fixed blocks are checked to parse as IPv4 and are not compared with each other: the API rejects an
overlap between two fixed blocks at apply.

## Using it with other modules

- **GKE:** pass `subnet_ids["gke"]` and `secondary_range_names["gke"]` to the cluster.
- **Cloud SQL with a private address:** pass `network_id`, and make the instance depend on
  `private_services_connection_id`, because the instance cannot be created before the peering
  exists.
- **Allowlists:** `nat_address` is the stable egress address of private workloads in the NAT
  region.

## Naming

The network is `<prefix>-<name>`, where the prefix is `context.name_prefix` or
`<tenant>-<environment>-<component>`. Subnets add `-<key>` (keys up to 24 characters); the NAT
router, gateway and address add `-nat`; the private services range adds `-psa`. Compute names allow
63 characters, so the network name is capped at 38. A precondition fails the plan otherwise.

## Cost shape

The network and subnets are free. Billed when turned on: Cloud NAT per gateway hour and per GB
processed, the reserved address while it exists, and flow logs by volume (sampling and the 10-minute
aggregation keep it low). Dynamic port allocation costs nothing extra; one static address carries
about 64,000 ports, so with `max_ports_per_vm = 4096` at least 15 VMs at their peak share it, and a
larger fleet adds an address. Egress to the internet is billed whatever path it takes. Private services
access has no charge of its own.

## Adopting an existing network

Set `name_override` to the existing network name, add `moved` or `import` blocks for the network
and each subnet, and require a plan that shows no changes (ADR-0013). Subnets keep their names only
if they already follow `<network>-<key>`.

```hcl
moved {
  from = google_compute_network.main
  to   = module.network.google_compute_network.this[0]
}
```

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | No automatic subnets, no ingress firewall rules, Private Google Access so workloads need no public address, egress through one known address | Every ingress path is a deliberate rule in the root |
| Reliability | Deletion protection on every resource that would cut connectivity if lost; Cloud NAT and Cloud Router are regional managed services, not zonal VMs; dynamic NAT port allocation so a busy node does not exhaust its ports | Teardown takes a tfvars change first; dynamic allocation gives up endpoint-independent mapping, which some peer-to-peer protocols need |
| Cost optimization | NAT and private services access off until needed; flow logs sampled and aggregated | Lower sampling means less detail in an investigation |
| Operational excellence | Names and labels derived from context; sized ranges allocated by Google; outputs shaped for the GKE and Cloud SQL modules | Allocated blocks are known after apply, not at plan |
| Performance | Regional routing keeps routes local; NAT ports follow demand per VM | Cross-region designs need `routing_mode = "GLOBAL"` |
| Sustainability | Nothing runs until a workload uses it | None |

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.14, < 2.0 |
| google | >= 8.3, < 9.0 |

## Providers

| Name | Version |
| ---- | ------- |
| google | >= 8.3, < 9.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| context | ../../_internal/context | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [google_compute_address.nat](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_address) | resource |
| [google_compute_global_address.private_services](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_global_address) | resource |
| [google_compute_network.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_network) | resource |
| [google_compute_router.nat](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_router) | resource |
| [google_compute_router_nat.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_router_nat) | resource |
| [google_compute_subnetwork.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_subnetwork) | resource |
| [google_network_connectivity_internal_range.auto](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/network_connectivity_internal_range) | resource |
| [google_service_networking_connection.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/service_networking_connection) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| name | Logical name of this network, unique within the component. Kebab-case. The network is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>; subnets are <network>-<key>. | `string` | n/a | yes |
| project_id | Project that owns the network. | `string` | n/a | yes |
| deletion_protection | When enabled, Terraform refuses to destroy the network, its subnets, the NAT address and the private services connection (deletion_policy PREVENT). Disabled, the private services peering is removed on destroy so the network can be deleted. | ```object({ enabled = optional(bool, true) })``` | `{}` | no |
| enabled | Set false to create nothing. Every output is then null or empty. | `bool` | `true` | no |
| ip_allocation | Where sized ranges ("/20") in var.subnets are allocated from. pool is the address space to search (one block per network keeps peered networks apart: 10.0.0.0/12 here, 10.16.0.0/12 in the next). exclude lists blocks to skip, such as on-premises or another VPC's ranges. Fixed blocks in var.subnets are excluded automatically. | ```object({ pool = optional(string, "10.0.0.0/8") exclude = optional(list(string), []) })``` | `{}` | no |
| name_override | Verbatim network name, only for adopting a network that predates the naming convention (ADR-0013). Leave null for new networks. | `string` | `null` | no |
| nat | Cloud NAT for outbound traffic from private workloads in one region. Off by default, because a NAT gateway is billed by the hour (MS-14.2). When enabled, every subnet range in that region is translated through one reserved static address, so the egress path keeps a stable identity for allowlists; static_address = false lets Google allocate addresses instead. Only errors are logged. dynamic_port_allocation (on by default) gives each VM min_ports_per_vm ports and grows it on demand up to max_ports_per_vm, so a busy node does not exhaust its ports while idle ones hold few; with it on, both are powers of two, min at least 32 and max above min. Off, every VM gets a fixed min_ports_per_vm and max_ports_per_vm is not used. Dynamic allocation turns endpoint-independent mapping off, which it requires. | ```object({ enabled = optional(bool, false) region = optional(string) static_address = optional(bool, true) dynamic_port_allocation = optional(bool, true) min_ports_per_vm = optional(number, 64) max_ports_per_vm = optional(number, 4096) })``` | `{}` | no |
| private_services_access | Private services access, for managed services that sit in Google's network with a private address only (Cloud SQL, Memorystore). Off by default. When enabled, the module reserves an internal range of /prefix_length (16-24) and peers it with servicenetworking.googleapis.com. | ```object({ enabled = optional(bool, false) prefix_length = optional(number, 20) })``` | `{}` | no |
| routing_mode | REGIONAL (routers advertise only their region's subnets) or GLOBAL (all regions). | `string` | `"REGIONAL"` | no |
| subnets | Subnets, keyed by a short kebab-case name: region, IPv4 cidr, and optional secondary ranges keyed by range name (for GKE pods and services). A cidr or secondary range is either a fixed block (10.10.0.0/20) or a size alone (/20): a size reserves a free block of that size from ip_allocation.pool through a Google internal range, so ranges never need hand-planning and never overlap within the network. Private Google Access is always on. Flow logs are on, sampled at flow_logs_sampling (0-1); set it to 0 to turn them off for that subnet. | ```map(object({ region = string cidr = string secondary_ranges = optional(map(string), {}) flow_logs_sampling = optional(number, 0.1) }))``` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| nat_address | Reserved static egress address of the NAT gateway, for allowlists. Null when NAT is off or uses automatic addresses. |
| network_id | Network id, projects/<project>/global/networks/<name>. Null when the module is disabled. |
| network_name | Network name. Null when the module is disabled. |
| network_self_link | Network self link, for resources that take a URI. Null when the module is disabled. |
| private_services_connection_id | Id of the private services connection. Reference it (or depends_on the module) before creating a private-address Cloud SQL instance. Null when private services access is off. |
| private_services_range_name | Name of the reserved private services range. Null when private services access is off. |
| secondary_range_names | Secondary range names per subnet, keyed like var.subnets, for GKE ip_allocation_policy. Empty when the module is disabled. |
| subnet_cidrs | Primary IPv4 block of each subnet, keyed like var.subnets, including blocks allocated from ip_allocation.pool (known after apply). Empty when the module is disabled. |
| subnet_ids | Subnet ids, projects/<project>/regions/<region>/subnetworks/<name>, keyed like var.subnets. Empty when the module is disabled. |
| subnet_self_links | Subnet self links, keyed like var.subnets. Empty when the module is disabled. |
<!-- END_TF_DOCS -->
