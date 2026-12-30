output "auth_config_id" {
  description = "Id of the project's sign-in configuration, projects/<project>/config. Null when the module is disabled."
  value       = one(google_identity_platform_config.this[*].id)
}

output "browser_key_id" {
  description = "Full resource name of the browser key, projects/<project>/locations/global/keys/<key>. Not the key string. Null when the module is disabled or the key is unmanaged."
  value       = one(google_apikeys_key.browser[*].id)
}
