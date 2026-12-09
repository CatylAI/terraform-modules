module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "gcp-vpc-network"
  name_override = var.name_override
}

# The module creates no firewall rules. Google Cloud denies ingress by default, so nothing reaches
# a workload until a root opens a specific path.

locals {
  deletion_policy = var.deletion_protection.enabled ? "PREVENT" : "DELETE"
  subnets         = var.enabled ? var.subnets : {}
  nat_on          = var.enabled && var.nat.enabled
  nat_static      = local.nat_on && var.nat.static_address
  psa_on          = var.enabled && var.private_services_access.enabled

  # A size alone ("/20") means: allocate a free block of that size from ip_allocation.pool.
  auto = { for r in flatten([
    for key, s in local.subnets : concat(
      startswith(s.cidr, "/") ? [{ id = key, subnet = key, range = null, size = tonumber(trimprefix(s.cidr, "/")) }] : [],
      [for name, cidr in s.secondary_ranges : { id = "${key}/${name}", subnet = key, range = name, size = tonumber(trimprefix(cidr, "/")) } if startswith(cidr, "/")]
    )
  ]) : r.id => r }

  # Fixed blocks are excluded from allocation, so a sized range never lands on one.
  fixed = distinct(compact(flatten([
    for s in values(local.subnets) : concat(startswith(s.cidr, "/") ? [] : [s.cidr], [for c in values(s.secondary_ranges) : startswith(c, "/") ? "" : c])
  ])))
}

resource "google_compute_network" "this" {
  count = var.enabled ? 1 : 0

  project                 = var.project_id
  name                    = module.context.name
  auto_create_subnetworks = false
  routing_mode            = var.routing_mode
  deletion_policy         = local.deletion_policy

  lifecycle {
    precondition {
      condition     = can(regex("^[a-z]([-a-z0-9]{0,36}[a-z0-9])?$", module.context.name))
      error_message = "The network name must be at most 38 characters of lowercase letters, digits and hyphens, starting with a letter and not ending with a hyphen; subnet, router and address names add up to 25 characters to it. Shorten name or context.component, or set a shorter context.name_prefix. When adopting an existing network, set name_override to its name (ADR-0013)."
    }
  }
}

resource "google_network_connectivity_internal_range" "auto" {
  for_each = local.auto

  project           = var.project_id
  name              = each.value.range == null ? "${module.context.name}-${each.value.subnet}" : "${module.context.name}-${each.value.subnet}-${each.value.range}"
  description       = "Allocated by gcp/vpc-network for subnet ${each.value.subnet}${each.value.range == null ? "" : " range ${each.value.range}"}."
  network           = google_compute_network.this[0].id
  usage             = "FOR_VPC"
  peering           = "FOR_SELF"
  prefix_length     = each.value.size
  target_cidr_range = [var.ip_allocation.pool]
  # Null when there is nothing to exclude.
  exclude_cidr_ranges = length(concat(var.ip_allocation.exclude, local.fixed)) > 0 ? concat(var.ip_allocation.exclude, local.fixed) : null
  labels              = module.context.labels
  deletion_policy     = local.deletion_policy

  allocation_options {
    allocation_strategy = "FIRST_SMALLEST_FITTING"
  }

  lifecycle {
    precondition {
      condition     = length(each.value.range == null ? "${module.context.name}-${each.value.subnet}" : "${module.context.name}-${each.value.subnet}-${each.value.range}") <= 63
      error_message = "The internal range name <network>-<subnet>-<range> is longer than 63 characters. Shorten the subnet key or secondary range name."
    }
  }
}

resource "google_compute_subnetwork" "this" {
  for_each = local.subnets

  project                  = var.project_id
  name                     = "${module.context.name}-${each.key}"
  network                  = google_compute_network.this[0].id
  region                   = each.value.region
  ip_cidr_range            = startswith(each.value.cidr, "/") ? null : each.value.cidr
  reserved_internal_range  = startswith(each.value.cidr, "/") ? "networkconnectivity.googleapis.com/${google_network_connectivity_internal_range.auto[each.key].id}" : null
  private_ip_google_access = true
  deletion_policy          = local.deletion_policy

  dynamic "secondary_ip_range" {
    for_each = each.value.secondary_ranges
    content {
      range_name              = secondary_ip_range.key
      ip_cidr_range           = startswith(secondary_ip_range.value, "/") ? null : secondary_ip_range.value
      reserved_internal_range = startswith(secondary_ip_range.value, "/") ? "networkconnectivity.googleapis.com/${google_network_connectivity_internal_range.auto["${each.key}/${secondary_ip_range.key}"].id}" : null
    }
  }

  dynamic "log_config" {
    for_each = each.value.flow_logs_sampling > 0 ? [each.value.flow_logs_sampling] : []
    content {
      aggregation_interval = "INTERVAL_10_MIN"
      flow_sampling        = log_config.value
      metadata             = "INCLUDE_ALL_METADATA"
    }
  }
}

resource "google_compute_address" "nat" {
  count = local.nat_static ? 1 : 0

  project         = var.project_id
  name            = "${module.context.name}-nat"
  region          = var.nat.region
  address_type    = "EXTERNAL"
  labels          = module.context.labels
  deletion_policy = local.deletion_policy
}

resource "google_compute_router" "nat" {
  count = local.nat_on ? 1 : 0

  project = var.project_id
  name    = "${module.context.name}-nat"
  network = google_compute_network.this[0].id
  region  = var.nat.region
}

resource "google_compute_router_nat" "this" {
  count = local.nat_on ? 1 : 0

  project                            = var.project_id
  name                               = "${module.context.name}-nat"
  router                             = google_compute_router.nat[0].name
  region                             = var.nat.region
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
  nat_ip_allocate_option             = local.nat_static ? "MANUAL_ONLY" : "AUTO_ONLY"
  nat_ips                            = local.nat_static ? [google_compute_address.nat[0].self_link] : []

  # Dynamic allocation grows a VM's ports on demand, so a busy node does not run out while idle
  # ones hold few. It and endpoint-independent mapping are mutually exclusive.
  enable_dynamic_port_allocation      = var.nat.dynamic_port_allocation
  enable_endpoint_independent_mapping = var.nat.dynamic_port_allocation ? false : null
  min_ports_per_vm                    = var.nat.min_ports_per_vm
  max_ports_per_vm                    = var.nat.dynamic_port_allocation ? var.nat.max_ports_per_vm : null

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

resource "google_compute_global_address" "private_services" {
  count = local.psa_on ? 1 : 0

  project         = var.project_id
  name            = "${module.context.name}-psa"
  network         = google_compute_network.this[0].id
  purpose         = "VPC_PEERING"
  address_type    = "INTERNAL"
  prefix_length   = var.private_services_access.prefix_length
  labels          = module.context.labels
  deletion_policy = local.deletion_policy
}

resource "google_service_networking_connection" "this" {
  count = local.psa_on ? 1 : 0

  network                 = google_compute_network.this[0].id
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.private_services[0].name]
  # Unprotected, the peering is removed on destroy even while a producer still uses it, so the
  # network itself can be deleted.
  deletion_policy = var.deletion_protection.enabled ? "PREVENT" : "REMOVE_PEERING"
}
