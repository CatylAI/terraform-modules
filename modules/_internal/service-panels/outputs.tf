output "panels" {
  description = "Panels by key, in the shape the renderers take."
  value       = local.panels
}

output "sections" {
  description = "Sections in order, each a title and its panels' keys. A key without a panel is one the service has no data for."
  value       = local.layout
}

output "panel_order" {
  description = "Every panel key there may ever be, in an order that only grows, for a renderer that numbers panels."
  value       = concat(local.known_panels, [for i in range(200 - length(local.known_panels)) : "reserved-${i}"], [for e in local.extra_panels : e.key])
}

output "queries" {
  description = "PromQL selectors for alerts on the same requests: all, failed, latency (buckets), to_ms (their factor to milliseconds) and run_labels."
  value = {
    all        = local.all
    failed     = local.failed
    latency    = local.latency
    to_ms      = local.source.to_ms
    run_labels = local.run_labels
  }
}
