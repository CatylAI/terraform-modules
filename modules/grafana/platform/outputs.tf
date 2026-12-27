output "datasource" {
  description = "What grafana/service takes as its datasource input, or null when enabled is false."
  value = var.enabled ? {
    uid        = grafana_data_source.metrics[0].uid
    type       = "stackdriver"
    project_id = var.metrics_project_id
    logs_uid   = one(grafana_data_source.logs[*].uid)
  } : null
}

output "dashboard_url" {
  description = "Address of the platform dashboard, or null when enabled is false."
  value       = module.board.dashboard_url
}

output "folder_uid" {
  description = "Folder of the platform dashboard and rules, or null when enabled is false."
  value       = module.board.folder_uid
}

output "alert_queries" {
  description = "Every alert's PromQL, by key, to run by hand against data with a known answer."
  value       = var.enabled ? { for k, r in local.rules : k => r.query } : {}
}
