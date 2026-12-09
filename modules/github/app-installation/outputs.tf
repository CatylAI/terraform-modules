output "repositories" {
  description = "Repositories this module attaches to the installation, keyed as in var.repositories, each value the repository name. Repositories attached outside this module are not listed. Null when the module is disabled."
  value       = var.enabled ? { for k, r in github_app_installation_repository.this : k => r.repository } : null
}
