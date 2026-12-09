output "id" {
  description = "Full resource name of the repository, projects/<project>/locations/<location>/repositories/<id>. Null when the module is disabled."
  value       = one(google_artifact_registry_repository.this[*].id)
}

output "repository_id" {
  description = "Short id of the repository. Null when the module is disabled."
  value       = one(google_artifact_registry_repository.this[*].repository_id)
}

output "registry_uri" {
  description = "Image reference prefix, <location>-docker.pkg.dev/<project>/<id>. Append /<image>:<tag>. Null when the module is disabled."
  value       = one(google_artifact_registry_repository.this[*].registry_uri)
}
