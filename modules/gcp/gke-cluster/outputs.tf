output "name" {
  description = "Cluster name. Null when the module is disabled."
  value       = one(google_container_cluster.this[*].name)
}

output "location" {
  description = "Cluster location (the region). Null when the module is disabled."
  value       = one(google_container_cluster.this[*].location)
}

output "id" {
  description = "Cluster id, projects/<project>/locations/<region>/clusters/<name>. Null when the module is disabled."
  value       = one(google_container_cluster.this[*].id)
}

output "dns_endpoint" {
  description = "The control plane's DNS-based endpoint, the only one the cluster has (gke-<id>.<region>.gke.goog). Clients authenticate with IAM; no CA certificate is needed. Null when the module is disabled."
  value       = try(google_container_cluster.this[0].control_plane_endpoints_config[0].dns_endpoint_config[0].endpoint, null)
}

output "ca_certificate" {
  description = "Base64-encoded cluster CA certificate. The DNS endpoint does not need it, and this module turns the IP endpoints off; it is here for tools that ask for one. Null when the module is disabled."
  value       = try(google_container_cluster.this[0].master_auth[0].cluster_ca_certificate, null)
}

output "workload_identity_pool" {
  description = "Workload Identity pool, <project>.svc.id.goog: grant a Google service account roles/iam.workloadIdentityUser for serviceAccount:<pool>[<namespace>/<ksa>]. Null when the module is disabled."
  value       = var.enabled ? "${var.project_id}.svc.id.goog" : null
}
