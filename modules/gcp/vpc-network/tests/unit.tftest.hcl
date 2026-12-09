# The outputs are read at plan time, so computed values get realistic values during plan rather than
# the mock's random strings (or unknowns).
mock_provider "google" {
  mock_resource "google_compute_network" {
    override_during = plan
    defaults = {
      id        = "projects/acme-uat/global/networks/acme-uat-orders-main"
      self_link = "https://www.googleapis.com/compute/v1/projects/acme-uat/global/networks/acme-uat-orders-main"
    }
  }
  mock_resource "google_network_connectivity_internal_range" {
    override_during = plan
    defaults = {
      id = "projects/acme-uat/locations/global/internalRanges/acme-uat-orders-main-gke"
    }
  }
  mock_resource "google_compute_address" {
    override_during = plan
    defaults = {
      address   = "203.0.113.10"
      self_link = "https://www.googleapis.com/compute/v1/projects/acme-uat/regions/us-east1/addresses/acme-uat-orders-main-nat"
    }
  }
}

variables {
  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "main"
  project_id = "acme-uat"
}

run "network_secure_defaults" {
  command = plan

  assert {
    condition     = google_compute_network.this[0].name == "acme-uat-orders-main" && google_compute_network.this[0].project == "acme-uat"
    error_message = "network name must follow <tenant>-<environment>-<component>-<name>, in project_id."
  }
  assert {
    condition     = google_compute_network.this[0].auto_create_subnetworks == false
    error_message = "the network must be custom mode: no automatic subnets."
  }
  assert {
    condition     = google_compute_network.this[0].routing_mode == "REGIONAL"
    error_message = "routing is regional by default."
  }
  assert {
    condition     = google_compute_network.this[0].deletion_policy == "PREVENT"
    error_message = "the network must be deletion-protected by default."
  }
  assert {
    condition     = length(google_compute_subnetwork.this) == 0 && length(google_compute_router_nat.this) == 0 && length(google_compute_address.nat) == 0 && length(google_service_networking_connection.this) == 0
    error_message = "no subnets, NAT or private services access by default."
  }
}

run "subnet_secure_defaults" {
  command = plan
  variables {
    subnets = { gke = { region = "us-east1", cidr = "10.10.0.0/20" } }
  }

  assert {
    condition     = google_compute_subnetwork.this["gke"].name == "acme-uat-orders-main-gke" && google_compute_subnetwork.this["gke"].region == "us-east1" && google_compute_subnetwork.this["gke"].ip_cidr_range == "10.10.0.0/20"
    error_message = "a subnet is named <network>-<key>, in its region, with its cidr."
  }
  assert {
    condition     = google_compute_subnetwork.this["gke"].network == "projects/acme-uat/global/networks/acme-uat-orders-main"
    error_message = "subnets must belong to this network."
  }
  assert {
    condition     = google_compute_subnetwork.this["gke"].private_ip_google_access == true
    error_message = "Private Google Access must be on."
  }
  assert {
    condition     = google_compute_subnetwork.this["gke"].log_config[0].flow_sampling == 0.1 && google_compute_subnetwork.this["gke"].log_config[0].aggregation_interval == "INTERVAL_10_MIN"
    error_message = "flow logs are on at 10% sampling, aggregated every 10 minutes, by default."
  }
  assert {
    condition     = google_compute_subnetwork.this["gke"].deletion_policy == "PREVENT" && length(google_compute_subnetwork.this["gke"].secondary_ip_range) == 0
    error_message = "subnets are deletion-protected and have no secondary ranges by default."
  }
}

run "fixed_blocks_create_no_internal_ranges" {
  command = plan
  variables {
    subnets = { gke = { region = "us-east1", cidr = "10.10.0.0/20", secondary_ranges = { pods = "10.20.0.0/16" } } }
  }

  assert {
    condition     = length(google_network_connectivity_internal_range.auto) == 0
    error_message = "fixed blocks must not reserve internal ranges."
  }
  assert {
    condition     = google_compute_subnetwork.this["gke"].reserved_internal_range == null
    error_message = "a fixed primary block must not reference an internal range."
  }
}

run "sized_primary_range_is_allocated" {
  command = plan
  variables {
    subnets = { gke = { region = "us-east1", cidr = "/20" } }
  }

  assert {
    condition     = google_network_connectivity_internal_range.auto["gke"].name == "acme-uat-orders-main-gke" && google_network_connectivity_internal_range.auto["gke"].prefix_length == 20
    error_message = "a sized primary range reserves an internal range named <network>-<key> of that size."
  }
  assert {
    condition     = google_network_connectivity_internal_range.auto["gke"].usage == "FOR_VPC" && google_network_connectivity_internal_range.auto["gke"].peering == "FOR_SELF"
    error_message = "the internal range must be for this VPC's own subnets."
  }
  assert {
    condition     = google_network_connectivity_internal_range.auto["gke"].target_cidr_range == tolist(["10.0.0.0/8"]) && google_network_connectivity_internal_range.auto["gke"].exclude_cidr_ranges == null
    error_message = "allocation searches 10.0.0.0/8 by default, with nothing excluded."
  }
  assert {
    condition     = google_network_connectivity_internal_range.auto["gke"].allocation_options[0].allocation_strategy == "FIRST_SMALLEST_FITTING"
    error_message = "allocation packs ranges with FIRST_SMALLEST_FITTING."
  }
  assert {
    condition     = google_compute_subnetwork.this["gke"].reserved_internal_range == "networkconnectivity.googleapis.com/projects/acme-uat/locations/global/internalRanges/acme-uat-orders-main-gke"
    error_message = "a sized subnet must take its block from the internal range."
  }
  assert {
    condition     = google_network_connectivity_internal_range.auto["gke"].deletion_policy == "PREVENT" && google_network_connectivity_internal_range.auto["gke"].labels["module"] == "gcp-vpc-network"
    error_message = "internal ranges are deletion-protected and labelled (MS-3.4)."
  }
}

run "sized_secondary_ranges_exclude_fixed_blocks" {
  command = plan
  variables {
    subnets = {
      gke  = { region = "us-east1", cidr = "10.10.0.0/20", secondary_ranges = { pods = "/16", services = "10.30.0.0/20" } }
      data = { region = "us-east1", cidr = "/24" }
    }
    ip_allocation = { pool = "10.0.0.0/12", exclude = ["10.15.0.0/16"] }
  }

  assert {
    condition     = sort(keys(google_network_connectivity_internal_range.auto)) == sort(["data", "gke/pods"])
    error_message = "only sized ranges reserve internal ranges, keyed <subnet> and <subnet>/<range>."
  }
  assert {
    condition     = google_network_connectivity_internal_range.auto["gke/pods"].name == "acme-uat-orders-main-gke-pods" && google_network_connectivity_internal_range.auto["gke/pods"].prefix_length == 16
    error_message = "a sized secondary range reserves <network>-<subnet>-<range> of that size."
  }
  assert {
    condition     = google_network_connectivity_internal_range.auto["gke/pods"].target_cidr_range == tolist(["10.0.0.0/12"])
    error_message = "ip_allocation.pool must be the search space."
  }
  assert {
    condition     = toset(google_network_connectivity_internal_range.auto["data"].exclude_cidr_ranges) == toset(["10.15.0.0/16", "10.10.0.0/20", "10.30.0.0/20"])
    error_message = "allocation must skip ip_allocation.exclude and every fixed block in var.subnets."
  }
  assert {
    condition     = length([for r in google_compute_subnetwork.this["gke"].secondary_ip_range : r if r.range_name == "pods" && startswith(r.reserved_internal_range, "networkconnectivity.googleapis.com/")]) == 1
    error_message = "a sized secondary range must take its block from its internal range."
  }
  assert {
    condition     = length([for r in google_compute_subnetwork.this["gke"].secondary_ip_range : r if r.range_name == "services" && r.ip_cidr_range == "10.30.0.0/20" && r.reserved_internal_range == null]) == 1
    error_message = "a fixed secondary range keeps its block."
  }
}

run "nat_with_static_address" {
  command = plan
  variables {
    nat = { enabled = true, region = "us-east1" }
  }

  assert {
    condition     = google_compute_address.nat[0].name == "acme-uat-orders-main-nat" && google_compute_address.nat[0].address_type == "EXTERNAL" && google_compute_address.nat[0].region == "us-east1"
    error_message = "NAT reserves one external static address in its region by default."
  }
  assert {
    condition     = google_compute_router_nat.this[0].nat_ip_allocate_option == "MANUAL_ONLY" && google_compute_router_nat.this[0].nat_ips == toset(["https://www.googleapis.com/compute/v1/projects/acme-uat/regions/us-east1/addresses/acme-uat-orders-main-nat"])
    error_message = "NAT must translate through the reserved address."
  }
  assert {
    condition     = google_compute_router_nat.this[0].source_subnetwork_ip_ranges_to_nat == "ALL_SUBNETWORKS_ALL_IP_RANGES" && google_compute_router.nat[0].region == "us-east1"
    error_message = "NAT covers every subnet range in its region."
  }
  assert {
    condition     = google_compute_router_nat.this[0].log_config[0].enable == true && google_compute_router_nat.this[0].log_config[0].filter == "ERRORS_ONLY"
    error_message = "NAT logs errors only."
  }
  assert {
    condition     = output.nat_address == "203.0.113.10"
    error_message = "nat_address output must be the reserved address."
  }
  assert {
    condition     = google_compute_router_nat.this[0].enable_dynamic_port_allocation == true && google_compute_router_nat.this[0].enable_endpoint_independent_mapping == false
    error_message = "NAT allocates ports dynamically by default, with endpoint-independent mapping off as dynamic allocation requires."
  }
  assert {
    condition     = google_compute_router_nat.this[0].min_ports_per_vm == 64 && google_compute_router_nat.this[0].max_ports_per_vm == 4096
    error_message = "NAT gives each VM 64 ports, growing on demand to at most 4096, by default."
  }
}

run "nat_with_static_port_allocation" {
  command = plan
  variables {
    nat = { enabled = true, region = "us-east1", dynamic_port_allocation = false, min_ports_per_vm = 1000 }
  }

  assert {
    condition     = google_compute_router_nat.this[0].enable_dynamic_port_allocation == false && google_compute_router_nat.this[0].min_ports_per_vm == 1000 && google_compute_router_nat.this[0].max_ports_per_vm == null
    error_message = "dynamic_port_allocation = false must give every VM a fixed min_ports_per_vm and send no max_ports_per_vm."
  }
}

run "nat_with_larger_dynamic_range" {
  command = plan
  variables {
    nat = { enabled = true, region = "us-east1", min_ports_per_vm = 128, max_ports_per_vm = 65536 }
  }

  assert {
    condition     = google_compute_router_nat.this[0].min_ports_per_vm == 128 && google_compute_router_nat.this[0].max_ports_per_vm == 65536
    error_message = "min_ports_per_vm and max_ports_per_vm must be passed through."
  }
}

run "nat_with_automatic_addresses" {
  command = plan
  variables {
    nat = { enabled = true, region = "us-east1", static_address = false }
  }

  assert {
    condition     = length(google_compute_address.nat) == 0 && google_compute_router_nat.this[0].nat_ip_allocate_option == "AUTO_ONLY"
    error_message = "static_address = false must let Google allocate NAT addresses."
  }
  assert {
    condition     = output.nat_address == null
    error_message = "nat_address is null with automatic addresses."
  }
}

run "private_services_access" {
  command = plan
  variables {
    private_services_access = { enabled = true }
  }

  assert {
    condition     = google_compute_global_address.private_services[0].purpose == "VPC_PEERING" && google_compute_global_address.private_services[0].address_type == "INTERNAL" && google_compute_global_address.private_services[0].prefix_length == 20
    error_message = "private services access reserves an internal /20 peering range by default."
  }
  assert {
    condition     = google_service_networking_connection.this[0].service == "servicenetworking.googleapis.com" && google_service_networking_connection.this[0].reserved_peering_ranges == tolist(["acme-uat-orders-main-psa"])
    error_message = "the range must be peered with service networking."
  }
  assert {
    condition     = google_service_networking_connection.this[0].deletion_policy == "PREVENT" && google_compute_global_address.private_services[0].deletion_policy == "PREVENT"
    error_message = "the connection and its range must be deletion-protected by default."
  }
  assert {
    condition     = output.private_services_range_name == "acme-uat-orders-main-psa"
    error_message = "private_services_range_name output must be the range's name."
  }
}

run "naming_and_labels" {
  command = plan
  variables {
    context = { tenant = "acme", environment = "uat", component = "orders", repo = "orders-service", labels = { team = "platform" } }
    nat     = { enabled = true, region = "us-east1" }

    private_services_access = { enabled = true }
  }

  assert {
    condition     = google_compute_address.nat[0].labels["managed-by"] == "terraform" && google_compute_address.nat[0].labels["module"] == "gcp-vpc-network" && google_compute_address.nat[0].labels["team"] == "platform"
    error_message = "labels must be applied to the NAT address (MS-3.4)."
  }
  assert {
    condition     = google_compute_global_address.private_services[0].labels["environment"] == "uat" && google_compute_global_address.private_services[0].labels["component"] == "orders"
    error_message = "labels must be applied to the private services range (MS-3.4)."
  }
}

run "outputs" {
  command = plan
  variables {
    subnets = { gke = { region = "us-east1", cidr = "10.10.0.0/20", secondary_ranges = { services = "10.30.0.0/20", pods = "10.20.0.0/16" } } }
  }

  assert {
    condition     = output.network_id == "projects/acme-uat/global/networks/acme-uat-orders-main" && output.network_name == "acme-uat-orders-main" && endswith(output.network_self_link, "/networks/acme-uat-orders-main")
    error_message = "network outputs must be the network's id, name and self link."
  }
  assert {
    condition     = keys(output.subnet_ids) == ["gke"] && keys(output.subnet_self_links) == ["gke"]
    error_message = "subnet outputs must be keyed like var.subnets."
  }
  assert {
    condition     = keys(output.secondary_range_names) == ["gke"] && output.secondary_range_names["gke"] == tolist(["pods", "services"])
    error_message = "secondary_range_names must list each subnet's range names, sorted."
  }
  assert {
    condition     = output.nat_address == null && output.private_services_range_name == null && output.private_services_connection_id == null
    error_message = "NAT and private services outputs are null when those are off."
  }
  assert {
    condition     = length(output.subnet_cidrs) == 1 && output.subnet_cidrs["gke"] == "10.10.0.0/20"
    error_message = "subnet_cidrs must map each subnet to its primary block."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables {
    enabled = false
    subnets = { gke = { region = "us-east1", cidr = "10.10.0.0/20" } }
    nat     = { enabled = true, region = "us-east1" }

    private_services_access = { enabled = true }
  }

  assert {
    condition     = length(google_compute_network.this) == 0 && length(google_compute_subnetwork.this) == 0 && length(google_compute_address.nat) == 0 && length(google_compute_router.nat) == 0 && length(google_compute_router_nat.this) == 0 && length(google_compute_global_address.private_services) == 0 && length(google_service_networking_connection.this) == 0
    error_message = "enabled = false must create nothing."
  }
  assert {
    condition     = output.network_id == null && output.network_name == null && output.network_self_link == null && output.subnet_ids == {} && output.subnet_self_links == {} && output.subnet_cidrs == {} && output.secondary_range_names == {} && output.nat_address == null && output.private_services_range_name == null && output.private_services_connection_id == null
    error_message = "every output must be null or empty when disabled."
  }
}

run "adopts_existing_name" {
  command = plan
  variables { name_override = "legacy-vpc" }

  assert {
    condition     = google_compute_network.this[0].name == "legacy-vpc"
    error_message = "name_override must be used verbatim."
  }
}

run "complete_configuration" {
  command = plan
  variables {
    routing_mode        = "GLOBAL"
    deletion_protection = { enabled = false }
    subnets = {
      gke = {
        region             = "us-east1"
        cidr               = "10.10.0.0/20"
        secondary_ranges   = { pods = "10.20.0.0/16", services = "10.30.0.0/20" }
        flow_logs_sampling = 0.5
      }
      data = { region = "us-west1", cidr = "10.11.0.0/24", flow_logs_sampling = 0 }
    }
    nat                     = { enabled = true, region = "us-east1" }
    private_services_access = { enabled = true, prefix_length = 16 }
  }

  assert {
    condition     = google_compute_network.this[0].routing_mode == "GLOBAL"
    error_message = "routing_mode must be passed through."
  }
  assert {
    condition     = google_compute_network.this[0].deletion_policy == "DELETE" && google_compute_subnetwork.this["gke"].deletion_policy == "DELETE" && google_compute_address.nat[0].deletion_policy == "DELETE"
    error_message = "deletion protection must be switchable off for scratch environments."
  }
  assert {
    condition     = google_service_networking_connection.this[0].deletion_policy == "REMOVE_PEERING"
    error_message = "unprotected, the private services peering must be removed on destroy so the network can be deleted."
  }
  assert {
    condition     = length(google_compute_subnetwork.this["gke"].secondary_ip_range) == 2 && length([for r in google_compute_subnetwork.this["gke"].secondary_ip_range : r if r.range_name == "pods" && r.ip_cidr_range == "10.20.0.0/16"]) == 1
    error_message = "secondary ranges must be passed through by name."
  }
  assert {
    condition     = google_compute_subnetwork.this["gke"].log_config[0].flow_sampling == 0.5 && length(google_compute_subnetwork.this["data"].log_config) == 0
    error_message = "flow_logs_sampling must set sampling, and 0 must turn flow logs off."
  }
  assert {
    condition     = google_compute_global_address.private_services[0].prefix_length == 16
    error_message = "private_services_access.prefix_length must be passed through."
  }
}

run "rejects_invalid_routing_mode" {
  command = plan
  variables { routing_mode = "regional" }
  expect_failures = [var.routing_mode]
}

run "rejects_invalid_subnet_key" {
  command = plan
  variables { subnets = { GKE = { region = "us-east1", cidr = "10.10.0.0/20" } } }
  expect_failures = [var.subnets]
}

run "rejects_invalid_subnet_region" {
  command = plan
  variables { subnets = { gke = { region = "US-EAST1", cidr = "10.10.0.0/20" } } }
  expect_failures = [var.subnets]
}

run "rejects_invalid_cidr" {
  command = plan
  variables { subnets = { gke = { region = "us-east1", cidr = "10.10.0.0/40" } } }
  expect_failures = [var.subnets]
}

run "rejects_ipv6_cidr" {
  command = plan
  variables { subnets = { gke = { region = "us-east1", cidr = "fd00::/64" } } }
  expect_failures = [var.subnets]
}

run "rejects_invalid_secondary_range" {
  command = plan
  variables { subnets = { gke = { region = "us-east1", cidr = "10.10.0.0/20", secondary_ranges = { pods = "not-a-cidr" } } } }
  expect_failures = [var.subnets]
}

run "rejects_invalid_secondary_range_name" {
  command = plan
  variables { subnets = { gke = { region = "us-east1", cidr = "10.10.0.0/20", secondary_ranges = { Pods = "10.20.0.0/16" } } } }
  expect_failures = [var.subnets]
}

run "rejects_flow_logs_sampling_above_one" {
  command = plan
  variables { subnets = { gke = { region = "us-east1", cidr = "10.10.0.0/20", flow_logs_sampling = 2 } } }
  expect_failures = [var.subnets]
}

run "rejects_size_outside_range" {
  command = plan
  variables { subnets = { gke = { region = "us-east1", cidr = "/30" } } }
  expect_failures = [var.subnets]
}

run "rejects_invalid_ip_allocation_pool" {
  command = plan
  variables { ip_allocation = { pool = "10.0.0.0" } }
  expect_failures = [var.ip_allocation]
}

run "rejects_internal_range_name_too_long" {
  command = plan
  variables { subnets = { gke = { region = "us-east1", cidr = "10.10.0.0/20", secondary_ranges = { "a-secondary-range-name-that-is-much-too-long" = "/16" } } } }
  expect_failures = [google_network_connectivity_internal_range.auto["gke/a-secondary-range-name-that-is-much-too-long"]]
}

run "rejects_nat_without_region" {
  command = plan
  variables { nat = { enabled = true } }
  expect_failures = [var.nat]
}

run "rejects_nat_min_ports_out_of_range" {
  command = plan
  variables { nat = { enabled = true, region = "us-east1", dynamic_port_allocation = false, min_ports_per_vm = 1 } }
  expect_failures = [var.nat]
}

run "rejects_nat_dynamic_min_ports_not_power_of_two" {
  command = plan
  variables { nat = { enabled = true, region = "us-east1", min_ports_per_vm = 100 } }
  expect_failures = [var.nat]
}

run "rejects_nat_dynamic_min_ports_below_32" {
  command = plan
  variables { nat = { enabled = true, region = "us-east1", min_ports_per_vm = 16 } }
  expect_failures = [var.nat]
}

run "rejects_nat_dynamic_max_not_above_min" {
  command = plan
  variables { nat = { enabled = true, region = "us-east1", min_ports_per_vm = 4096, max_ports_per_vm = 4096 } }
  expect_failures = [var.nat]
}

run "rejects_nat_dynamic_max_not_power_of_two" {
  command = plan
  variables { nat = { enabled = true, region = "us-east1", max_ports_per_vm = 5000 } }
  expect_failures = [var.nat]
}

run "rejects_small_private_services_range" {
  command = plan
  variables { private_services_access = { enabled = true, prefix_length = 28 } }
  expect_failures = [var.private_services_access]
}

run "rejects_invalid_project_id" {
  command = plan
  variables { project_id = "Bad_Project" }
  expect_failures = [var.project_id]
}

run "rejects_network_name_too_long" {
  command = plan
  variables { name = "a-network-name-that-runs-much-too-long" }
  expect_failures = [google_compute_network.this[0]]
}
