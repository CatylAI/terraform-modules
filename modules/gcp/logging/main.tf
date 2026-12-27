module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "gcp-logging"
  name_override = var.name_override
}

locals {
  exclusive_buckets = { for k, b in var.buckets : k => b if b.exclusive }

  # What leaves _Default: noise, less anything that reports a problem, and what a bucket of its own holds.
  exclusions = merge(
    { for k, x in var.exclusions : k => {
      description = x.description
      # sample() keeps the lines of one request together only by chance; that is fine for noise.
      filter = "(${x.filter}) AND severity<WARNING${x.percent == 100 ? "" : " AND sample(insertId, ${x.percent / 100})"}"
    } },
    { for k, b in local.exclusive_buckets : "moved-${k}" => {
      description = "Stored in the ${k} bucket instead."
      filter      = b.filter
    } },
  )

  # Google's name in PromQL: the first slash becomes a colon, and every other symbol an underscore.
  promql_names = { for k, m in var.metrics : k => "logging_googleapis_com:user_${k}" }
}

resource "google_logging_project_bucket_config" "default" {
  count = var.enabled && var.default_retention_days != null ? 1 : 0

  project        = var.project_id
  location       = "global"
  bucket_id      = "_Default"
  retention_days = var.default_retention_days
}

resource "google_logging_project_exclusion" "this" {
  for_each = var.enabled ? local.exclusions : {}

  project     = var.project_id
  name        = "${module.context.name}-${each.key}"
  description = each.value.description
  filter      = each.value.filter

  # Its bucket must be receiving before _Default stops.
  depends_on = [google_logging_project_sink.bucket]
}

resource "google_logging_project_bucket_config" "this" {
  for_each = var.enabled ? var.buckets : {}

  project          = var.project_id
  location         = each.value.location
  bucket_id        = "${module.context.name}-${each.key}"
  description      = each.value.description
  retention_days   = each.value.retention_days
  enable_analytics = each.value.analytics ? true : null
  deletion_policy  = var.deletion_protection.enabled ? "PREVENT" : "DELETE"

  dynamic "cmek_settings" {
    for_each = each.value.kms_key_name[*]
    content {
      kms_key_name = cmek_settings.value
    }
  }
}

resource "google_logging_project_sink" "bucket" {
  for_each = var.enabled ? var.buckets : {}

  project     = var.project_id
  name        = "${module.context.name}-${each.key}"
  description = each.value.description
  filter      = each.value.filter
  destination = "logging.googleapis.com/${google_logging_project_bucket_config.this[each.key].id}"
  # A sink into its own project's bucket needs no grant, but its writer should still be its own.
  unique_writer_identity = true
}

resource "google_logging_metric" "this" {
  for_each = var.enabled ? var.metrics : {}

  project          = var.project_id
  name             = each.key
  description      = each.value.description
  filter           = each.value.filter
  label_extractors = each.value.labels
  value_extractor  = each.value.value_extractor

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = each.value.value_extractor == null ? "INT64" : "DISTRIBUTION"
    unit        = each.value.unit

    dynamic "labels" {
      for_each = each.value.labels
      content {
        key        = labels.key
        value_type = "STRING"
      }
    }
  }
}
