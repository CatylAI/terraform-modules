# Applies the Grafana modules to the bench that ../up.sh starts: each service once through the Cloud
# Monitoring data source and once through Prometheus. ../check.py then compares what fires with what
# the seeded data says must fire.
terraform {
  required_version = ">= 1.14, < 2.0"

  required_providers {
    grafana = {
      source  = "grafana/grafana"
      version = ">= 5.3, < 6.0"
    }
  }
}

provider "grafana" {
  url  = "http://127.0.0.1:13000"
  auth = "anonymous"
}

# The people: three webhooks that write down what they receive.
resource "grafana_apps_notifications_receiver_v1beta1" "hook" {
  for_each = toset(["chat", "pager", "deadman"])

  metadata {
    uid = each.key
  }
  spec {
    title = each.key
    webhook_v1 {
      uid = each.key
      url = "http://metadata.google.internal/hook/${each.key}"
    }
  }
}

module "platform" {
  source = "../../../modules/grafana/platform"

  context            = { tenant = "acme", environment = "uat", component = "live", repo = "terraform-modules" }
  name               = "platform"
  metrics_project_id = "acme-monitoring"
  runbook_url        = "https://docs.example.com/runbook"
  delivery = {
    post                   = { contact_point = grafana_apps_notifications_receiver_v1beta1.hook["chat"].spec.title }
    page                   = { contact_point = grafana_apps_notifications_receiver_v1beta1.hook["pager"].spec.title }
    watchdog_contact_point = grafana_apps_notifications_receiver_v1beta1.hook["deadman"].spec.title
  }
  log_sinks    = { good = "good", bad = "bad" }
  nat_gateways = { good = "good", bad = "bad" }
  collector    = { selector = "job=\"collector\"" }
}

# Google cannot be reached: its canary must fire. One root owns delivery, so it has none.
module "blind" {
  source = "../../../modules/grafana/platform"

  context                = { tenant = "acme", environment = "uat", component = "live", repo = "terraform-modules" }
  name                   = "blind"
  metrics_project_id     = "acme-offline"
  metrics_datasource_uid = "google-offline"
  runbook_url            = "https://docs.example.com/runbook"
}

resource "grafana_data_source" "prometheus" {
  name = "Prometheus"
  uid  = "prom"
  type = "prometheus"
  url  = "http://prometheus:9090"
}

locals {
  cases = {
    healthy-google = { svc = "healthy", type = "stackdriver", source = "cloud-run", project = "acme-monitoring" }
    broken-google  = { svc = "broken", type = "stackdriver", source = "cloud-run", project = "acme-monitoring" }
    healthy-otel   = { svc = "healthy", type = "prometheus", source = "otel", project = "acme-monitoring" }
    broken-otel    = { svc = "broken", type = "prometheus", source = "otel", project = "acme-monitoring" }
    healthy-lb     = { svc = "healthy", type = "prometheus", source = "load-balancer", project = "acme-monitoring" }
    broken-lb      = { svc = "broken", type = "stackdriver", source = "load-balancer", project = "acme-monitoring" }
    # Too few requests for a ratio to mean much.
    tiny-google = { svc = "tiny", type = "stackdriver", source = "cloud-run", project = "acme-monitoring" }
    tiny-otel   = { svc = "tiny", type = "prometheus", source = "otel", project = "acme-monitoring" }
    blip-google = { svc = "blip", type = "stackdriver", source = "cloud-run", project = "acme-monitoring" }
    blip-otel   = { svc = "blip", type = "prometheus", source = "otel", project = "acme-monitoring" }
    # Nothing has these labels: every heartbeat must fire, and nothing else.
    silent-google = { svc = "silent", type = "stackdriver", source = "cloud-run", project = "acme-monitoring" }
    # The API refuses this project, as when the role is missing.
    denied-google = { svc = "healthy", type = "stackdriver", source = "cloud-run", project = "acme-denied" }
    # The API cannot be reached at all.
    offline-google = { svc = "healthy", type = "stackdriver", source = "cloud-run", project = "acme-offline" }
  }
}

module "service" {
  source   = "../../../modules/grafana/service"
  for_each = local.cases

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "live"
    repo        = "terraform-modules"
  }
  name         = each.key
  service_kind = each.value.source == "load-balancer" ? "frontend" : each.value.source == "otel" ? "agent" : "api"
  release      = "1.42.0"
  datasource = {
    uid        = each.value.type == "stackdriver" ? module.platform.datasource.uid : grafana_data_source.prometheus.uid
    type       = each.value.type
    project_id = each.value.project
  }
  runbook_url = "https://docs.example.com/runbook"
  requests = {
    source        = each.value.source
    resource      = each.value.svc
    project_id    = each.value.source == "otel" ? null : "acme-prod"
    version_label = each.value.source == "otel" ? "service_version" : null
  }
  thresholds = { latency_p95_ms = 800, expect_traffic = true }
  # broken-otel is nobody's problem: it must fire and tell no one.
  routing = { reach = each.key == "broken-otel" ? "none" : each.key == "broken-lb" ? "post" : "page" }
  slo     = { target_pct = 99.9, low_traffic = endswith(each.key, "lb") || contains(["tiny", "blip"], each.value.svc) }

  cloud_run     = { service = each.value.svc, project_id = "acme-prod", expect_instances = true }
  load_balancer = { url_map = each.value.svc, project_id = "acme-prod" }
  uptime_checks = { site = { check_id = each.value.svc } }
  databases     = { main = { id = "acme-prod:${each.value.svc}" } }
  subscriptions = { outbox = { id = each.value.svc, project_id = "acme-prod" } }
  jobs          = { import = { job = each.value.svc, project_id = "acme-prod", every_minutes = 30 } }
  dependencies  = { selector = "job=\"${each.value.svc}\"" }
  tool_calls    = { metric = "agent_tool_calls_total", tool_label = "tool" }
  log_events    = { "Payment refused" = { metric = "logging_googleapis_com:user_payment_refused" } }

  failure_scenarios = [
    { scenario = "The payment provider is down", shown_by = "Calls to dependencies", alerts = "Requests are failing" },
    { scenario = "The database is full", shown_by = "Databases", alerts = "Database main is running out of disk" },
  ]
  panels = [{
    title  = "Extra"
    panels = [{ title = "Custom", type = "top", queries = [{ expr = "topk(10, sum by (tool) (increase(agent_tool_calls_total[$window])))", legend = "{{tool}}" }] }]
  }]
}
