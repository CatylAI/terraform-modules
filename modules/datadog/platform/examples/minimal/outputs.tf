output "google_principal" {
  description = "Datadog's Google identity, to be granted the token creator role on the service account."
  value       = module.platform.google_principal
}
