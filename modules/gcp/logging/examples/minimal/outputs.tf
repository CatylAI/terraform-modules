output "metric_promql_names" {
  description = "Names to use in grafana/service and gcp/monitoring."
  value       = module.logging.metric_promql_names
}
