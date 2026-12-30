output "datasource" {
  description = "What grafana/service takes as its datasource input, or null when enabled is false. With publish = false the data source is yours to create, under this uid."
  value = var.enabled ? {
    uid        = try(grafana_data_source.metrics[0].uid, var.metrics_datasource_uid)
    type       = var.metrics_datasource_type
    project_id = var.metrics_project_id
    logs_uid   = try(grafana_data_source.logs[0].uid, var.logs_datasource_uid)
  } : null
}

output "dashboard_url" {
  description = "Address of the platform dashboard, or null when enabled is false."
  value       = module.board.dashboard_url
}

output "dashboard_json" {
  description = "The dashboard as JSON, for a Grafana that reads dashboards from files (publish = false). Null when enabled is false."
  value       = var.enabled ? module.board.dashboard : null
}

output "folder_uid" {
  description = "Folder of the platform dashboard and rules, or null when enabled is false."
  value       = module.board.folder_uid
}

output "alert_queries" {
  description = "Every alert's PromQL, by key, to run by hand against data with a known answer."
  value       = var.enabled && var.publish ? { for k, r in local.rules : k => r.query } : {}
}
