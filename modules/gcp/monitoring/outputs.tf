output "notification_channel_ids" {
  description = "Ids of the email channels the module created, by notify_emails key, for alerts defined elsewhere."
  value       = { for k, c in google_monitoring_notification_channel.email : k => c.id }
}

output "alert_policy_ids" {
  description = "Alert policy ids, by alerts key."
  value       = { for k, p in google_monitoring_alert_policy.alert : k => p.id }
}

output "uptime_check_ids" {
  description = "Uptime check ids (the check_id metric label), by uptime_checks key."
  value       = { for k, u in google_monitoring_uptime_check_config.https : k => u.uptime_check_id }
}

output "dashboard_ids" {
  description = "Dashboard ids, by dashboards key."
  value       = { for k, x in google_monitoring_dashboard.this : k => x.id }
}
