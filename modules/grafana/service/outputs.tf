output "dashboard_uid" {
  description = "Dashboard uid, or null when enabled is false."
  value       = module.board.dashboard_uid
}

output "dashboard_url" {
  description = "Full address of the dashboard, or null when enabled is false."
  value       = module.board.dashboard_url
}

output "folder_uid" {
  description = "Folder that holds the dashboard and rules, or null when enabled is false."
  value       = module.board.folder_uid
}

output "alert_names" {
  description = "Every alert's title, by key. The key is also its alert label. Empty when enabled is false."
  value       = var.enabled ? { for k, r in local.rules : k => r.title } : {}
}

output "alert_queries" {
  description = "Every alert's PromQL, by key, to run by hand against data with a known answer. A query that matches nothing looks exactly like a healthy one."
  value       = var.enabled ? { for k, r in local.rules : k => r.query } : {}
}
