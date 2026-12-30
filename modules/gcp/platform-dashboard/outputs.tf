output "dashboard_id" {
  description = "Id of the dashboard, or null when enabled is false."
  value       = one(google_monitoring_dashboard.this[*].id)
}

output "dashboard_json" {
  description = "The dashboard in Cloud Monitoring's JSON, or null when enabled is false."
  value       = var.enabled ? module.board.dashboard_json : null
}
