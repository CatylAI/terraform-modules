output "tiers" {
  description = "Burn-rate alert tiers by name: burn_rate, long_minutes, short_minutes, priority, threshold_pct (failed share of requests that is this burn), budget_pct (share of the window's budget spent when it fires) and min_failures (failed requests the long window must hold before the tier may fire)."
  value       = local.tiers
}

output "priorities" {
  description = "Priority 1 to 4, as strings, to severity, pages and notifies."
  value       = local.priorities
}

output "layout" {
  description = "The dashboard for service_kind: an ordered list of { title, blocks }, where blocks are ordered block names. A backend leaves out a block it has no data for, and a group left with none."
  value       = concat([for g in local.kinds[var.service_kind] : local.group[g]], [for g in local.others : g if length(g.blocks) > 0])
}
