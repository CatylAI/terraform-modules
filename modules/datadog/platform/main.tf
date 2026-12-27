module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "datadog-platform"
  name_override = var.name_override
}

module "core" {
  source = "../../_internal/observability"

  service_kind = "api"
  routing      = var.routing
  slo          = { target_pct = 99, window_days = 30, low_traffic = false } # unused here
}

locals {
  title       = module.context.name
  labels      = [for k, v in module.context.labels : "${k}:${v}"]
  tags        = concat(local.labels, ["env:${module.context.labels["environment"]}", "monitor_set:${local.title}"])
  integration = var.enabled ? var.google_integration[*] : []
}

# Datadog impersonates the service account, so there is no key to leak or rotate.
resource "datadog_integration_gcp_sts" "this" {
  count = length(local.integration)

  client_email                = var.google_integration.service_account_email
  account_tags                = local.labels
  automute                    = true
  resource_collection_enabled = var.google_integration.collect_resources
  # These two are separate products with their own price.
  is_cspm_enabled                    = false
  is_security_command_center_enabled = false

  project_filter_configs   = [{ type = "project_id", filters = toset(var.google_integration.projects) }]
  region_filter_configs    = toset(var.google_integration.regions)
  metric_namespace_configs = [for n in var.google_integration.disabled_namespaces : { id = n, disabled = true, filters = toset([]) }]
}
