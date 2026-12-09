output "repositories" {
  description = "Repositories this module attaches to the installation, keyed as in var.repositories, each value the repository name. In the default additive mode, repositories attached outside this module are not listed; in authoritative mode this is the installation's whole list. Null when the module is disabled."
  # One of the two maps is always empty: the additive attachments, or the authoritative list.
  value = !var.enabled ? null : merge(
    { for k, r in github_app_installation_repository.this : k => r.repository },
    { for k, r in var.repositories : k => r if length(github_app_installation_repositories.this) == 1 },
  )
}
