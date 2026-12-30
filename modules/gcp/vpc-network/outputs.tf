output "network_id" {
  description = "Network id, projects/<project>/global/networks/<name>. Null when the module is disabled."
  value       = one(google_compute_network.this[*].id)
}

output "network_name" {
  description = "Network name. Null when the module is disabled."
  value       = one(google_compute_network.this[*].name)
}

output "network_self_link" {
  description = "Network self link, for resources that take a URI. Null when the module is disabled."
  value       = one(google_compute_network.this[*].self_link)
}

output "subnet_ids" {
  description = "Subnet ids, projects/<project>/regions/<region>/subnetworks/<name>, keyed like var.subnets. Empty when the module is disabled."
  value       = { for key, s in google_compute_subnetwork.this : key => s.id }
}

output "subnet_names" {
  description = "Subnet names, keyed like var.subnets. Empty when the module is disabled."
  value       = { for key, s in google_compute_subnetwork.this : key => s.name }
}

output "subnet_self_links" {
  description = "Subnet self links, keyed like var.subnets. Empty when the module is disabled."
  value       = { for key, s in google_compute_subnetwork.this : key => s.self_link }
}

output "subnet_cidrs" {
  description = "Primary IPv4 block of each subnet, keyed like var.subnets, including blocks allocated from ip_allocation.pool (known after apply). Empty when the module is disabled."
  value       = { for key, s in google_compute_subnetwork.this : key => s.ip_cidr_range }
}

output "secondary_range_names" {
  description = "Secondary range names per subnet, keyed like var.subnets, for GKE ip_allocation_policy. Empty when the module is disabled."
  value       = { for key, s in local.subnets : key => sort(keys(s.secondary_ranges)) }
}

output "nat_address" {
  description = "Reserved static egress address of the NAT gateway, for allowlists. Null when NAT is off or uses automatic addresses."
  value       = one(google_compute_address.nat[*].address)
}

output "private_services_range_name" {
  description = "Name of the reserved private services range. Null when private services access is off."
  value       = one(google_compute_global_address.private_services[*].name)
}

output "private_services_connection_id" {
  description = "Id of the private services connection. Reference it (or depends_on the module) before creating a private-address Cloud SQL instance. Null when private services access is off."
  value       = one(google_service_networking_connection.this[*].id)
}
