output "name" {
  description = "Service name. Null when the module is disabled."
  value       = one(google_cloud_run_v2_service.this[*].name)
}

output "id" {
  description = "Service id, projects/<project>/locations/<region>/services/<name>. Null when the module is disabled."
  value       = one(google_cloud_run_v2_service.this[*].id)
}

output "uri" {
  description = "The service's https URL, with its Google-managed certificate. Null when the module is disabled."
  value       = one(google_cloud_run_v2_service.this[*].uri)
}

output "service_account" {
  description = "Email of the identity the service runs as, for granting it access elsewhere. Null when the module is disabled."
  value       = var.enabled ? var.service_account : null
}
