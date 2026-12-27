module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "grafana-platform"
  name_override = var.name_override
}

module "core" {
  source = "../../_internal/observability"

  service_kind = "api"
  routing      = var.routing
  slo          = { target_pct = 99, window_days = 30, low_traffic = false } # unused here
}

locals {
  labels = { for k, v in module.context.labels : replace(k, "-", "_") => v }
}

# --- data sources --------------------------------------------------------------------------------

resource "grafana_data_source" "metrics" {
  count = var.enabled && var.publish ? 1 : 0

  name = "Google Cloud Monitoring (${var.metrics_project_id})"
  uid  = var.metrics_datasource_uid
  type = "stackdriver"
  # gce is the service account Grafana runs as. The only other type that can alert needs a key file.
  json_data_encoded = jsonencode({ authenticationType = "gce", defaultProject = var.metrics_project_id })
}

resource "grafana_data_source" "logs" {
  count = var.enabled && var.publish && var.logs_datasource_uid != null ? 1 : 0

  name              = "Google Cloud Logging (${var.metrics_project_id})"
  uid               = var.logs_datasource_uid
  type              = "googlecloud-logging-datasource"
  json_data_encoded = jsonencode({ authenticationType = "gce", defaultProject = var.metrics_project_id })
}

# --- delivery ------------------------------------------------------------------------------------

locals {
  delivery = var.enabled && var.publish ? var.delivery[*] : []

  # One contact point per audience that is given as addresses.
  email_audiences = merge([for d in local.delivery : merge(
    length(d.post.emails) > 0 ? { post = d.post.emails } : {},
    try(length(d.page.emails), 0) > 0 ? { page = d.page.emails } : {},
  )]...)

  post_to = try(coalesce(var.delivery.post.contact_point, try(grafana_apps_notifications_receiver_v1beta1.email["post"].spec.title, null)), null)
  page_to = try(coalesce(var.delivery.page.contact_point, try(grafana_apps_notifications_receiver_v1beta1.email["page"].spec.title, null)), null)
}

resource "grafana_apps_notifications_receiver_v1beta1" "email" {
  for_each = local.email_audiences

  metadata {
    uid = "${module.context.name}-${each.key}"
  }
  spec {
    title = "${module.context.name}-${each.key}"
    email_v1 {
      uid          = "email"
      addresses    = each.value
      single_email = true
    }
  }
}

resource "grafana_apps_notifications_timeinterval_v1beta1" "always" {
  count = length(local.delivery)

  metadata {
    uid = "${module.context.name}-always"
  }
  spec {
    name = "${module.context.name}-always"
    time_intervals {
      times = [{ start_time = "00:00", end_time = "24:00" }]
    }
  }
}

# Routes are tried in order, and the first match ends the search unless it says continue. Alerts of one
# service arrive as one message: an outage sets off several at once.
resource "grafana_notification_policy" "this" {
  count = length(local.delivery)

  contact_point   = local.post_to # an alert without our labels is still heard
  group_by        = ["service", "alertname"]
  group_wait      = "30s"
  group_interval  = "5m"
  repeat_interval = "${var.delivery.repeat_hours}h"

  dynamic "policy" {
    for_each = var.delivery.watchdog_contact_point[*]
    content {
      contact_point   = policy.value
      group_by        = ["alertname"]
      group_wait      = "0s"
      group_interval  = "1m"
      repeat_interval = "5m"
      matcher {
        label = "watchdog"
        match = "="
        value = "true"
      }
    }
  }

  # When a data source fails, every rule on it raises one of these with its own labels. Without this
  # route a short fault at Google would page once for each priority 1 rule. The canary does the paging.
  policy {
    contact_point   = local.post_to
    group_by        = ["alertname"]
    repeat_interval = "${var.delivery.repeat_hours}h"
    matcher {
      label = "alertname"
      match = "=~"
      value = "DatasourceError|DatasourceNoData"
    }
  }

  dynamic "policy" {
    for_each = var.delivery.page == null ? [] : [local.page_to]
    content {
      contact_point   = policy.value
      group_by        = ["service"]
      group_wait      = "10s"
      repeat_interval = "${var.delivery.page_repeat_hours}h"
      continue        = true # a page is posted too
      matcher {
        label = "page"
        match = "="
        value = "true"
      }
    }
  }

  policy {
    contact_point = local.post_to
    group_by      = ["service"]
    matcher {
      label = "notify"
      match = "="
      value = "true"
    }
  }

  # Shown in Grafana, sent to nobody.
  policy {
    contact_point = local.post_to
    group_by      = ["service"]
    mute_timings  = [grafana_apps_notifications_timeinterval_v1beta1.always[0].spec.name]
    matcher {
      label = "notify"
      match = "="
      value = "false"
    }
  }
}

resource "grafana_rule_group" "watchdog" {
  count = var.enabled && var.publish && try(var.delivery.watchdog_contact_point, null) != null ? 1 : 0

  name             = "${module.context.name}-watchdog"
  folder_uid       = module.board.folder_uid
  interval_seconds = 60

  rule {
    name           = "${module.context.name}: Watchdog"
    condition      = "A"
    for            = "0s"
    no_data_state  = "Alerting"
    exec_err_state = "Alerting"
    labels         = merge(local.labels, { watchdog = "true", service = module.context.name, page = "false", notify = "false" })
    annotations = {
      summary     = "Always firing. The receiver raises the alarm when this stops arriving."
      runbook_url = var.runbook_url
    }
    data {
      ref_id         = "A"
      datasource_uid = "__expr__"
      model          = jsonencode({ refId = "A", type = "math", expression = "1 == 1" })
      relative_time_range {
        from = 0
        to   = 0
      }
    }
  }
}
