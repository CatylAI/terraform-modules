# gcp/vpc-network

One custom-mode VPC network with its subnets, optional Cloud NAT through a reserved static address,
and optional private services access for managed databases. Subnet ranges can be fixed blocks or
sizes that Google allocates from a pool, so no one hand-plans CIDRs. It creates no firewall rules.
It follows [the module standard](../../../docs/spec/module-standard.md).

```hcl
module "network" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/vpc-network?ref=gcp-vpc-network-v0.1.0" # x-release-please-version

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
| Private Google Access | on for every subnet | `private_google_access = false` per subnet, for one that must reach nothing |
| Use of a subnet | nobody is granted it | `network_users` per subnet: `roles/compute.networkUser` on that subnet, one additive grant per member |
| Default internet route | kept | `delete_default_routes = true` for a network with no way out; not together with NAT |
| Flow logs | on, 10% sampled, aggregated every 10 minutes | `flow_logs_sampling` per subnet (0-1); `0` turns them off for that subnet |
| Routing | regional | `routing_mode = "GLOBAL"` |
| Ingress firewall rules | none created; Google Cloud denies ingress by default | open paths in the root with a firewall rule per path |
| Cloud NAT | off (billed hourly, MS-14.2) | `nat = { enabled = true, region = "us-east1" }`: one reserved static address, every subnet range in that region, errors logged. `static_address = { enabled = false }` for automatic addresses; `subnets = ["app"]` to serve only the listed subnets |
| NAT ports per VM | dynamic: 64 to start, grown on demand to 4096 (endpoint-independent mapping off) | `nat.min_ports_per_vm` and `nat.max_ports_per_vm` (powers of two); `nat.dynamic_port_allocation = false` for a fixed `min_ports_per_vm` |
| Private services access | off | `private_services_access = { enabled = true }`: a /20 internal range peered with service networking. `prefix_length` 16-24 |
| Deletion | `deletion_policy = "PREVENT"` on the network, subnets, NAT address and private services range and connection | `deletion_protection = { enabled = false }` for scratch environments. Google can refuse to delete the peering for some time after its last Cloud SQL instance is gone; retry the destroy |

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

Set `name_override` to the network's name, add a `moved` block for each resource already in state
(or an `import` block for one that is not), and require a plan with nothing to add or destroy
(ADR-0013).

```hcl
module "network" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/vpc-network?ref=gcp-vpc-network-v0.1.0" # x-release-please-version

  context       = local.context
  name          = "main"
  name_override = "orders" # the network's name today
  project_id    = var.project_id

  subnets = {
    run = { region = var.region, cidr = "10.20.0.0/24", flow_logs_sampling = 0 } # orders-run
  }

  nat = {
    enabled                 = true
    region                  = var.region
    subnets                 = ["run"]
    name_override           = "orders" # the router and the gateway
    static_address          = { enabled = false }
    dynamic_port_allocation = false
  }

  deletion_protection = { enabled = false } # turn on in a second change
}

moved {
  from = google_compute_network.orders
  to   = module.network.google_compute_network.this[0]
}

moved {
  from = google_compute_subnetwork.run
  to   = module.network.google_compute_subnetwork.this["run"]
}

moved {
  from = google_compute_router.orders
  to   = module.network.google_compute_router.nat[0]
}

moved {
  from = google_compute_router_nat.orders
  to   = module.network.google_compute_router_nat.this[0]
}
```

These settings keep what the raw resource has:

| The raw resource | Input |
|---|---|
| has a description (network or NAT address) | `description`, `nat.static_address.description`. The provider replaces the resource when this changes |
| has a subnet, router, gateway or address not named by the convention | the `name_override` in `subnets`, `nat` or `nat.static_address` |
| sets `delete_default_routes_on_create` | `delete_default_routes = true`. It acts only at creation; on an adopted network it keeps the plan clean |
| has no flow logs, or no Private Google Access | `flow_logs_sampling = 0`, `private_google_access = false` |
| lists subnets on the gateway | `nat.subnets` |
| sets no port counts on the gateway | `nat.dynamic_port_allocation = false`, and leave `min_ports_per_vm` null |
| sets no `deletion_policy` | `deletion_protection = { enabled = false }`. Turning protection on afterwards changes Terraform state only, not the network |

Labels are the one change an adoption makes: the module's labels are added in place to the NAT
address and the private services range (MS-6.7). Networks, subnets, routers and gateways have none.

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | No automatic subnets, no ingress firewall rules, Private Google Access so workloads need no public address, egress through one known address | Every ingress path is a deliberate rule in the root |
| Reliability | Deletion protection on the network, subnets, NAT address and private services range and connection (the router and gateway can be recreated without losing an address); Cloud NAT and Cloud Router are regional managed services, not zonal VMs; dynamic NAT port allocation so a busy node does not exhaust its ports | Teardown takes a tfvars change first; dynamic allocation gives up endpoint-independent mapping, which some peer-to-peer protocols need |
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
| [google_compute_subnetwork_iam_member.network_user](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_subnetwork_iam_member) | resource |
| [google_network_connectivity_internal_range.auto](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/network_connectivity_internal_range) | resource |
| [google_service_networking_connection.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/service_networking_connection) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| name | Logical name of this network, unique within the component. Kebab-case. The network is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>; subnets are <network>-<key>. | `string` | n/a | yes |
| project_id | Project that owns the network. | `string` | n/a | yes |
| delete_default_routes | Set true to create the network without the default route to the internet, for workloads that must have no way out. Cloud NAT and Private Google Access need that route, so leave it false for a network that uses either. It acts only when the network is created: a later change does not touch the routes. | `bool` | `false` | no |
| deletion_protection | When enabled, Terraform refuses to destroy the network, its subnets, the NAT address, and the private services range and connection (deletion_policy PREVENT). | ```object({ enabled = optional(bool, true) })``` | `{}` | no |
| description | What the network is for. Null leaves it unset. It cannot change after creation: a new value replaces the network. | `string` | `null` | no |
| enabled | Set false to create nothing. Every output is then null or empty. | `bool` | `true` | no |
| ip_allocation | Where sized ranges ("/20") in var.subnets are allocated from. pool is the address space to search (one block per network keeps peered networks apart: 10.0.0.0/12 here, 10.16.0.0/12 in the next). exclude lists blocks to skip, such as on-premises or another VPC's ranges. Fixed blocks in var.subnets are excluded automatically. | ```object({ pool = optional(string, "10.0.0.0/8") exclude = optional(list(string), []) })``` | `{}` | no |
| name_override | Verbatim network name, only for adopting a network that predates the naming convention (ADR-0013). Leave null for new networks. | `string` | `null` | no |
| nat | Cloud NAT for outbound traffic from private workloads in one region. Off by default, because a gateway is billed (MS-14.2). Only errors are logged. When enabled:   region                   region of the gateway; required   subnets                  keys of the var.subnets entries it serves; null serves every subnet                            range in the region   static_address           one reserved egress address, for allowlists: enabled (default true;                            false lets Google allocate addresses), description, and name_override   dynamic_port_allocation  give each VM min_ports_per_vm ports and grow it on demand up to                            max_ports_per_vm, so a busy node does not run out while idle ones hold                            few. Both are then powers of two, min at least 32 and max above it.                            Turns endpoint-independent mapping off, which it requires. Off, every                            VM gets a fixed min_ports_per_vm, and max_ports_per_vm is not used   min_ports_per_vm         null is 64   name_override            verbatim router and gateway name Both name_override attributes are only for adopting resources not named <network>-nat (ADR-0013). | ```object({ enabled = optional(bool, false) region = optional(string) subnets = optional(set(string)) static_address = optional(object({ enabled = optional(bool, true) description = optional(string) name_override = optional(string) }), {}) dynamic_port_allocation = optional(bool, true) min_ports_per_vm = optional(number) max_ports_per_vm = optional(number, 4096) name_override = optional(string) })``` | `{}` | no |
| private_services_access | Private services access, for managed services that sit in Google's network with a private address only (Cloud SQL, Memorystore). Off by default. When enabled, the module reserves an internal range of /prefix_length (16-24) and peers it with servicenetworking.googleapis.com. | ```object({ enabled = optional(bool, false) prefix_length = optional(number, 20) })``` | `{}` | no |
| routing_mode | REGIONAL (routers advertise only their region's subnets) or GLOBAL (all regions). | `string` | `"REGIONAL"` | no |
| subnets | Subnets, keyed by a short kebab-case name. Each takes:   region                 region name   cidr                   a fixed IPv4 block (10.10.0.0/20), or a size alone (/20)   secondary_ranges       further ranges by range name (GKE pods and services), fixed or sized   flow_logs_sampling     share of flows logged, 0-1; 0 turns flow logs off for the subnet   private_google_access  reach Google APIs without an external address; false only for a subnet                          that must reach nothing   network_users          principals granted roles/compute.networkUser on the subnet, keyed by a                          stable member name, so they can attach workloads to it   name_override          verbatim subnet name, only for adopting one not named <network>-<key>                          (ADR-0013) A size reserves a free block of that size from ip_allocation.pool through a Google internal range, so ranges never need hand-planning and never overlap within the network. | ```map(object({ region = string cidr = string secondary_ranges = optional(map(string), {}) flow_logs_sampling = optional(number, 0.1) private_google_access = optional(bool, true) network_users = optional(map(string), {}) name_override = optional(string) }))``` | `{}` | no |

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
| subnet_names | Subnet names, keyed like var.subnets. Empty when the module is disabled. |
| subnet_self_links | Subnet self links, keyed like var.subnets. Empty when the module is disabled. |
<!-- END_TF_DOCS -->
