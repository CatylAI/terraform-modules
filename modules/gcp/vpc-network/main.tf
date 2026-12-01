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

resource "google_compute_subnetwork" "this" {
  for_each = local.subnets

  project                  = var.project_id
  name                     = "${module.context.name}-${each.key}"
  network                  = google_compute_network.this[0].id
  region                   = each.value.region
  ip_cidr_range            = each.value.cidr
  private_ip_google_access = true
  deletion_policy          = local.deletion_policy

  dynamic "secondary_ip_range" {
    for_each = each.value.secondary_ranges
    content {
      range_name    = secondary_ip_range.key
      ip_cidr_range = secondary_ip_range.value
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
