output "dns_endpoint" {
  description = "Control plane DNS endpoint."
  value       = module.cluster.dns_endpoint
}
