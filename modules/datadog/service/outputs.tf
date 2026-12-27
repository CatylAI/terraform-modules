output "dashboard_id" {
  description = "Dashboard id, or null when enabled is false."
  value       = one(datadog_dashboard_json.this[*].id)
}

output "slo_id" {
  description = "SLO id, or null without an slo or when enabled is false."
  value       = one(datadog_service_level_objective.this[*].id)
}

output "alert_names" {
  description = "Every alert's title, by key. The key is also its alert tag. Empty when enabled is false."
  value       = var.enabled ? { for k, w in local.words : k => w.title } : {}
}

output "alert_queries" {
  description = "Every metric query the alerts read, by key, to run by hand against data with a known answer. A composite's parts are <alert>/<part>. A query that matches nothing looks exactly like a healthy one."
  value       = var.enabled ? merge({ for k, r in local.single : k => r.query }, { for k, p in local.parts : k => p.query }) : {}
}

output "monitor_ids" {
  description = "Id of the monitor that notifies, by alert key, for downtimes and for composites elsewhere. Uptime checks have their own."
  value       = merge({ for k, m in datadog_monitor.single : k => m.id }, { for k, m in datadog_monitor.composite : k => m.id }, { for k, m in datadog_monitor.burn : k => m.id }, { for k, t in datadog_synthetics_test.uptime : k => tostring(t.monitor_id) })
}
