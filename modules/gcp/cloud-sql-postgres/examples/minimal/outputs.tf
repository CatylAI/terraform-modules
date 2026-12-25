output "connection_name" {
  description = "Connection name for the Cloud SQL Auth Proxy."
  value       = module.postgres.connection_name
}
