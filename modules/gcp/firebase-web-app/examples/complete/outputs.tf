output "auth_config" {
  description = "Id of the project's sign-in configuration."
  value       = module.web_app.auth_config_id
}
