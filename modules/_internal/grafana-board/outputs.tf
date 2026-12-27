output "dashboard_uid" {
  description = "Dashboard uid, or null when enabled is false."
  value       = one(grafana_dashboard.this[*].uid)
}

output "dashboard_url" {
  description = "Address of the dashboard, or null when enabled is false."
  value       = one(grafana_dashboard.this[*].url)
}

output "folder_uid" {
  description = "Folder that holds everything, or null when enabled is false."
  value       = var.enabled ? local.folder_uid : null
}

output "dashboard" {
  description = "The dashboard as JSON, for the caller's tests."
  value       = local.dashboard_json
}

output "rules" {
  description = "Labels, no-data state and query model of each rule, for the caller's tests."
  value = { for r in flatten([for g in grafana_rule_group.this : g.rule]) : r.labels["alert"] => {
    labels  = r.labels
    no_data = r.no_data_state
    model   = r.data[0].model
  } }
}
