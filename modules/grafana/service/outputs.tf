output "dashboard_uid" {
  description = "Dashboard uid, or null when enabled is false."
  value       = module.board.dashboard_uid
}

output "dashboard_url" {
  description = "Full address of the dashboard, or null when enabled is false."
  value       = module.board.dashboard_url
}

output "dashboard_json" {
  description = "The dashboard as JSON, for a Grafana that reads dashboards from files (publish = false). Null when enabled is false."
  value       = var.enabled ? module.board.dashboard : null
}

output "folder_uid" {
  description = "Folder that holds the dashboard and rules, or null when enabled is false."
  value       = module.board.folder_uid
}

output "alert_names" {
  description = "Every alert's title, by key. The key is also its alert label. Empty when enabled or publish is false."
  value       = var.enabled && var.publish ? { for k, r in local.rules : k => r.title } : {}
}

output "alert_queries" {
  description = "Every alert's PromQL, by key, to run by hand against data with a known answer. A query that matches nothing looks exactly like a healthy one."
  value       = var.enabled && var.publish ? { for k, r in local.rules : k => r.query } : {}
}
