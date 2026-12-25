module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "gcp-monitoring"
  name_override = var.name_override
}

locals {
  channels = concat(
    [for c in google_monitoring_notification_channel.email : c.id],
    values(var.notify_channels),
  )

  # An alert that tells nobody is worse than none: it looks like coverage.
  has_channel   = length(var.notify_emails) + length(var.notify_channels) > 0
  channel_error = "Alerts and uptime checks need at least one entry in notify_emails or notify_channels, or nobody hears about them."

  certificate_checks = { for k, u in var.uptime_checks : k => u if u.certificate_days > 0 }
}

resource "google_monitoring_notification_channel" "email" {
  for_each = var.enabled ? var.notify_emails : {}

  project      = var.project_id
  display_name = "${module.context.name}: ${each.key}"
  type         = "email"
  labels       = { email_address = each.value }
  user_labels  = module.context.labels
}

resource "google_monitoring_alert_policy" "alert" {
  for_each = var.enabled ? var.alerts : {}

  project      = var.project_id
  display_name = "${module.context.name}: ${each.value.title}"
  combiner     = "OR"
  enabled      = each.value.enabled
  severity     = each.value.severity
  user_labels  = module.context.labels

  conditions {
    display_name = each.value.title
    condition_prometheus_query_language {
      query                     = each.value.query
      duration                  = "${each.value.for_seconds}s"
      evaluation_interval       = "${each.value.evaluation_interval_seconds}s"
      disable_metric_validation = !each.value.validate_metric
    }
  }

  documentation {
    mime_type = "text/markdown"
    content   = each.value.documentation
  }

  alert_strategy {
    auto_close = "${each.value.auto_close_seconds}s"
  }

  notification_channels = local.channels

  lifecycle {
    precondition {
      condition     = local.has_channel
      error_message = local.channel_error
    }
  }
}

resource "google_monitoring_uptime_check_config" "https" {
  for_each = var.enabled ? var.uptime_checks : {}

  project      = var.project_id
  display_name = "${module.context.name}: ${each.value.host}"
  period       = "${each.value.period_seconds}s"
  timeout      = "${each.value.timeout_seconds}s"
  user_labels  = module.context.labels

  http_check {
    path         = each.value.path
    port         = 443
    use_ssl      = true
    validate_ssl = true
  }

  dynamic "content_matchers" {
    for_each = each.value.content == null ? [] : [each.value.content]
    content {
      content = content_matchers.value
      matcher = "CONTAINS_STRING"
    }
  }

  monitored_resource {
    type = "uptime_url"
    labels = {
      project_id = var.project_id
      host       = each.value.host
    }
  }

  lifecycle {
    precondition {
      condition     = local.has_channel
      error_message = local.channel_error
    }
  }
}

resource "google_monitoring_alert_policy" "down" {
  for_each = var.enabled ? var.uptime_checks : {}

  project      = var.project_id
  display_name = "${module.context.name}: ${each.value.host} is down"
  combiner     = "OR"
  severity     = "CRITICAL"
  user_labels  = module.context.labels

  # One failing region is usually the network in between; two or more is the endpoint.
  conditions {
    display_name = "${each.value.host} failing from two or more regions"
    condition_threshold {
      filter          = "metric.type=\"monitoring.googleapis.com/uptime_check/check_passed\" AND metric.label.check_id=\"${google_monitoring_uptime_check_config.https[each.key].uptime_check_id}\" AND resource.type=\"uptime_url\""
      comparison      = "COMPARISON_GT"
      threshold_value = 1
      duration        = "300s"
      aggregations {
        alignment_period     = "1200s"
        per_series_aligner   = "ALIGN_NEXT_OLDER"
        cross_series_reducer = "REDUCE_COUNT_FALSE"
        group_by_fields      = ["resource.label.host"]
      }
    }
  }

  documentation {
    mime_type = "text/markdown"
    content   = coalesce(each.value.documentation, "https://${each.value.host}${each.value.path} is failing its uptime check from two or more regions.")
  }

  notification_channels = local.channels
}

resource "google_monitoring_alert_policy" "certificate" {
  for_each = var.enabled ? local.certificate_checks : {}

  project      = var.project_id
  display_name = "${module.context.name}: ${each.value.host} certificate is expiring"
  combiner     = "OR"
  severity     = "WARNING"
  user_labels  = module.context.labels

  conditions {
    display_name = "${each.value.host} certificate expires in under ${each.value.certificate_days} days"
    condition_threshold {
      filter          = "metric.type=\"monitoring.googleapis.com/uptime_check/time_until_ssl_cert_expires\" AND metric.label.check_id=\"${google_monitoring_uptime_check_config.https[each.key].uptime_check_id}\" AND resource.type=\"uptime_url\""
      comparison      = "COMPARISON_LT"
      threshold_value = each.value.certificate_days
      duration        = "600s"
      aggregations {
        alignment_period     = "1200s"
        per_series_aligner   = "ALIGN_NEXT_OLDER"
        cross_series_reducer = "REDUCE_MEAN"
        group_by_fields      = ["resource.label.host"]
      }
    }
  }

  documentation {
    mime_type = "text/markdown"
    content   = "The certificate of ${each.value.host} was due to renew by now. Check its DNS records and the service that issues it."
  }

  notification_channels = local.channels
}

resource "google_monitoring_dashboard" "this" {
  for_each = var.enabled ? var.dashboards : {}

  project        = var.project_id
  dashboard_json = each.value
}
