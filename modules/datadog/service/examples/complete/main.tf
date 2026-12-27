# Keys come from the environment (DD_API_KEY and DD_APP_KEY), never from a variable or a file in git.
# Outside the US1 site, set api_url to your site's API address.
provider "datadog" {}

# Every input group exercised. In a root, these values live in envs/<env>.tfvars, not here.
module "api_monitoring" {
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
  service_kind  = "agent"
  release       = "1.42.0"
  runbook_url   = "https://docs.example.com/orders/runbook"
  handles       = { page = "@oncall-orders", notify = "@slack-orders" }

  requests = {
    source        = "apm"
    resource      = "orders-api"
    env           = "prod"
    metric        = "trace.http.server.request"
    failed_filter = "http.status_code:5*"
    endpoint_tag  = "resource_name"
    version_tag   = "version"
  }
  thresholds = {
    error_pct            = 5
    error_min_failures   = 2
    latency_p95_ms       = 800
    latency_min_requests = 20
    expect_traffic       = true
  }
  slo = {
    target_pct   = 99.9
    low_traffic  = true
    min_failures = 3
    policy_url   = "https://docs.example.com/orders/error-budget"
  }
  routing                  = { reach = "page", page_up_to = 1, notify_up_to = 2 }
  evaluation_delay_seconds = 900

  cloud_run     = { service = "acme-prod-orders-api", project_id = "acme-prod", expect_instances = true, memory_pct = 90 }
  load_balancer = { url_map = "acme-prod-orders", project_id = "acme-prod" }
  uptime_checks = { site = { url = "https://www.example.com/health", content = "ok", period_seconds = 300 } }
  databases     = { main = { id = "acme-prod:acme-prod-orders-db", disk_pct = 85 } }
  subscriptions = { outbox = { id = "acme-prod-orders-outbox", project_id = "acme-prod", max_age_seconds = 600 } }
  jobs          = { import = { job = "acme-prod-orders-import", project_id = "acme-prod", every_minutes = 360 } }
  dependencies  = { filter = "service:orders-api,env:prod" }
  tool_calls    = { metric = "agent.tool.calls", tool_tag = "tool_name" }
  log_events    = { "Payment refused" = "logs.orders.payment_refused" }
  logs_query    = "service:orders-api env:prod"

  failure_scenarios = [
    { scenario = "The payment provider is down", shown_by = "Calls to dependencies", alerts = "Requests are failing" },
    { scenario = "The database is full", shown_by = "Databases", alerts = "Database main is running out of disk" },
  ]

  alerts = {
    refunds-failing = {
      title     = "Refunds are failing"
      summary   = "At least one refund ended in anything but success in the last hour."
      action    = "Find the refund in the logs by its outcome and retry it."
      query     = "sum(last_1h):sum:orders.refunds{!outcome:ok} by {outcome}.as_count()"
      threshold = 0
      priority  = 2
    }
    price-feed-silent = {
      title     = "Prices have stopped updating"
      summary   = "No price update arrived for 30 minutes, so customers see old prices."
      action    = "Restart the price importer and read its last error."
      query     = "sum(last_30m):sum:orders.price_updates{*}.as_count()"
      op        = "lt"
      threshold = 1
      priority  = 2
      no_data   = "alert"
    }
  }

  panels = [{
    title = "Orders"
    panels = [
      { title = "Orders placed", type = "bars", queries = [{ expr = "sum:orders.placed{*} by {channel}.as_count()" }] },
      { title = "Top products", type = "top", queries = [{ expr = "sum:orders.placed{*} by {product}.as_count()" }] },
    ]
  }]

  catalog = {
    owner       = "platform"
    description = "Takes and tracks customer orders."
    tier        = "1"
    lifecycle   = "production"
    repo_url    = "https://github.com/example/orders-service"
    docs_url    = "https://docs.example.com/orders"
    depends_on  = ["service:payments"]
  }
}
