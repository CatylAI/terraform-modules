output "google_principal" {
  description = "Datadog's own Google identity, or null without google_integration. Grant it roles/iam.serviceAccountTokenCreator on the service account; until then no metric arrives."
  value       = one(datadog_integration_gcp_sts.this[*].delegate_account_email)
}

output "dashboard_id" {
  description = "Dashboard id, or null when nothing is watched or enabled is false."
  value       = one(datadog_dashboard_json.this[*].id)
}

output "log_metric_names" {
  description = "Metric name by log_metrics key, for log_events in datadog/service. Empty when enabled is false."
  value       = { for k, m in datadog_logs_metric.this : k => m.name }
}

output "alert_names" {
  description = "Every alert's title, by key. The key is also its alert tag. Empty when enabled is false."
  value       = { for k, r in local.alerts : k => r.title }
}

output "alert_queries" {
  description = "Every alert's metric query, by key, to run by hand against data with a known answer. A query that matches nothing looks exactly like a healthy one."
  value       = { for k, r in local.alerts : k => r.query }
}

output "monitor_ids" {
  description = "Monitor id by alert key, for downtimes and composites elsewhere."
  value       = { for k, m in datadog_monitor.this : k => m.id }
}
