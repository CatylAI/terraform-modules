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
  service_kind  = "agent"
  release       = "1.42.0"

  project_id = "acme-monitoring"

  runbook_url = "https://docs.example.com/orders/runbook"

  requests = {
    source         = "otel"
    resource       = "orders-api"
    metric         = "http_server_request_duration_seconds"
    endpoint_label = "http_route"
    version_label  = "service_version"
  }
  thresholds = {
    error_pct      = 5
    latency_p95_ms = 800
  }
  slo = {
    target_pct  = 99.9
    window_days = 30
    policy_url  = "https://docs.example.com/orders/error-budget"
  }

  cloud_run     = { service = "acme-prod-orders-api", project_id = "acme-prod", memory_pct = 90 }
  load_balancer = { url_map = "acme-prod-orders", project_id = "acme-prod" }
  databases     = { main = { id = "acme-prod:acme-prod-orders-db" } }
  subscriptions = { outbox = { id = "acme-prod-orders-outbox", project_id = "acme-prod" } }
  jobs          = { import = { job = "acme-prod-orders-import", project_id = "acme-prod" } }
  dependencies  = { selector = "job=\"orders-api\"" }
  tool_calls    = { metric = "agent_tool_calls_total", tool_label = "gen_ai_tool_name" }
  log_events    = { "Payment refused" = { metric = "logging_googleapis_com:user_payment_refused" } }

  failure_scenarios = [
    { scenario = "The payment provider is down", shown_by = "Calls to dependencies", alerts = "Requests are failing" },
    { scenario = "The database is full", shown_by = "Databases", alerts = "Database main is running out of disk" },
  ]

  panels = [{
    title = "Orders"
    panels = [
      { title = "Orders placed", type = "bars", queries = [{ expr = "sum by (channel) (increase(orders_placed_total[$__interval]))", legend = "{{channel}}" }] },
      { title = "Top products", type = "top", queries = [{ expr = "topk(10, sum by (product) (increase(orders_placed_total[$window])))", legend = "{{product}}" }] },
    ]
  }]
}
