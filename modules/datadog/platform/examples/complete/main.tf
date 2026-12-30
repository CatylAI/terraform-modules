# Keys come from the environment (DD_API_KEY and DD_APP_KEY), never from a variable or a file in git.
provider "datadog" {}

# Every input group exercised. In a root, these values live in envs/<env>.tfvars, not here.
module "platform" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "monitoring"
    repo        = "infrastructure"
    labels      = { team = "platform" }
  }
  name          = "platform"
  name_override = null
  runbook_url   = "https://docs.example.com/monitoring/runbook"
  handles       = { page = "@oncall-platform", notify = "@slack-platform" }

  routing                  = { reach = "page", page_up_to = 1, notify_up_to = 2 }
  evaluation_delay_seconds = 900

  google_integration = {
    service_account_email = "datadog@acme-monitoring.iam.gserviceaccount.com"
    projects              = ["acme-prod", "acme-uat"]
    regions               = ["us-east1", "global"]
    disabled_namespaces   = ["compute"]
    collect_resources     = true
  }
  canary_query = "sum:gcp.logging.log_entry_count{*}.as_count()"

  # First match wins: audit logs, then everything outside production, then the rest.
  log_indexes = [
    { name = "audit", filter = "source:gcp.audit", retention_days = 30, flex_days = 360, daily_limit = 1000000 },
    { name = "non-production", filter = "-env:prod", retention_days = 7, daily_limit = 5000000, warning_pct = 90 },
    {
      name        = "main"
      filter      = "*"
      daily_limit = 20000000
      exclusions = [
        { name = "health-checks", filter = "@http.url_details.path:/health" },
        { name = "debug", filter = "status:debug", share = 0.9 },
      ]
    },
  ]

  log_pipelines = {
    "Google Cloud Run" = {
      filter        = "source:gcp.cloud.run.revision"
      status_from   = ["data.severity"]
      service_from  = ["data.resource.labels.service_name"]
      message_from  = ["data.jsonPayload.message", "data.textPayload"]
      date_from     = ["data.timestamp"]
      trace_id_from = ["data.jsonPayload.trace_id"]
      span_id_from  = ["data.jsonPayload.span_id"]
      tags_from     = { env = ["data.jsonPayload.env"] }
    }
  }

  log_metrics = {
    "orders.payment_refused" = { filter = "service:orders-api @event:payment_refused", group_by = { env = "env", reason = "@reason" } }
    "orders.import_seconds"  = { filter = "service:orders-import @event:import_done", measure = "@seconds" }
  }

  sensitive_data = {
    filter   = "*"
    products = ["logs", "apm"]
    rules = {
      bearer-token = { pattern = "Bearer [A-Za-z0-9._~+/-]{20,}", keywords = ["authorization"] }
      email        = { pattern = "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}", action = "hash", priority = 3, exclude = ["service_account"] }
    }
  }

  log_sinks    = { audit = "org-audit" }
  nat_gateways = { main = "acme-prod-nat" }
  collector    = { filter = "service:otel-collector", signals = ["spans", "metric_points", "log_records"], failed_pct = 5, queue_pct = 80 }
}
