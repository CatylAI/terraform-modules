output "panels" {
  description = "Panels by key, in the shape the renderers take."
  value       = local.panels
}

output "sections" {
  description = "Sections in order, each a title and its panels' keys."
  value       = local.sections
}

output "panel_order" {
  description = "Every panel key, in an order that only grows, for a renderer that numbers panels."
  # Append here; never reorder.
  value = [
    "alerts", "canary", "run_requests", "run_errors", "run_latency", "run_instances", "run_cpu", "run_memory", "db_cpu",
    "db_disk", "collector_flow", "collector_send", "collector_queue", "log_volume", "sinks", "nat_drops", "nat_connections", "nat_bytes",
  ]
}

output "collector" {
  description = "PromQL for alerts on the telemetry collector: up, its uptime metric, and collected, its counts by outcome and window."
  value       = { up = local.up, collected = local.collected }
}
