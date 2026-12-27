# Every input group exercised. In a root, these values live in envs/<env>.tfvars, not here.
module "api_dashboard" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "orders"
    repo        = "orders-service"
    labels      = { team = "platform" }
  }
  name          = "api"
  name_override = null
  folder        = { uid = "orders" }
  service_kind  = "agent"
  release       = "1.42.0"

  datasource = {
    uid        = "google-metrics"
    type       = "stackdriver"
    project_id = "acme-monitoring"
    logs_uid   = "google-logs"
  }

  runbook_url = "https://docs.example.com/orders/runbook"

  requests = {
    source         = "otel"
    resource       = "orders-api"
    metric         = "http_server_request_duration_seconds"
    endpoint_label = "http_route"
    version_label  = "service_version"
  }
  thresholds = {
    error_pct          = 5
    error_min_failures = 2
    latency_p95_ms     = 800
    expect_traffic     = true
  }
  slo = {
    target_pct  = 99.9
    window_days = 30
    low_traffic = true
    policy_url  = "https://docs.example.com/orders/error-budget"
  }
  routing                  = { reach = "page", page_up_to = 1, notify_up_to = 2 }
  evaluation_delay_seconds = 240

  cloud_run     = { service = "acme-prod-orders-api", project_id = "acme-prod", expect_instances = true, memory_pct = 90 }
  load_balancer = { url_map = "acme-prod-orders", project_id = "acme-prod" }
  uptime_checks = { site = { check_id = "site-abc123", project_id = "acme-monitoring" } }
  databases     = { main = { id = "acme-prod:acme-prod-orders-db", disk_pct = 85 } }
  subscriptions = { outbox = { id = "acme-prod-orders-outbox", project_id = "acme-prod", max_age_seconds = 600 } }
  jobs          = { import = { job = "acme-prod-orders-import", project_id = "acme-prod", every_minutes = 360 } }
  dependencies  = { selector = "job=\"orders-api\"" }
  tool_calls    = { metric = "agent_tool_calls_total", tool_label = "gen_ai_tool_name" }
  log_events    = { "Payment refused" = { metric = "logging_googleapis_com:user_payment_refused" } }

  failure_scenarios = [
    { scenario = "The payment provider is down", shown_by = "Calls to dependencies", alerts = "Requests are failing" },
    { scenario = "The database is full", shown_by = "Databases", alerts = "Database main is running out of disk" },
  ]

  alerts = {
    refunds-failing = {
      title     = "Refunds are failing"
      summary   = "At least one refund ended in anything but success in the last hour."
      action    = "Find the refund in the logs by its outcome and retry it."
      query     = "sum by (outcome) (increase(orders_refunds_total{outcome!=\"ok\"}[1h]))"
      threshold = 0
      priority  = 2
    }
    price-feed-silent = {
      title       = "Prices have stopped updating"
      summary     = "No price update arrived for 30 minutes, so customers see old prices."
      action      = "Restart the price importer and read its last error."
      query       = "sum(increase(orders_price_updates_total[30m]))"
      op          = "lt"
      threshold   = 1
      priority    = 2
      for_minutes = 5
      no_data     = "alert"
    }
  }

  panels = [{
    title = "Orders"
    panels = [
      { title = "Orders placed", type = "bars", queries = [{ expr = "sum by (channel) (increase(orders_placed_total[$__interval]))", legend = "{{channel}}" }] },
      { title = "Top products", type = "top", queries = [{ expr = "topk(10, sum by (product) (increase(orders_placed_total[$window])))", legend = "{{product}}" }] },
    ]
  }]
}
