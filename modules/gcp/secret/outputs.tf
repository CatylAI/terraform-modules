output "id" {
  description = "Secret Manager reference to the container, projects/<project>/secrets/<id>, the form other modules accept for a secret (MS-6.2). Null when the module is disabled."
  value       = one(google_secret_manager_secret.this[*].id)
}

output "secret_id" {
  description = "Short id of the container within its project. Null when the module is disabled."
  value       = one(google_secret_manager_secret.this[*].secret_id)
}
