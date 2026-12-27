output "metric_promql_names" {
  description = "Name of each metric in PromQL, by metrics key, for grafana/service's log_events and gcp/monitoring's alerts. Add monitored_resource, such as {monitored_resource=\"cloud_run_revision\"}: Google refuses the query without it. For a metric with a value_extractor, append _bucket, _count or _sum."
  value       = var.enabled ? local.promql_names : {}
}

output "bucket_ids" {
  description = "Full id of each log bucket, by buckets key."
  value       = { for k, b in google_logging_project_bucket_config.this : k => b.id }
}

output "sink_names" {
  description = "Sink names, by buckets key, for grafana/platform's log_sinks."
  value       = { for k, s in google_logging_project_sink.bucket : k => s.name }
}
