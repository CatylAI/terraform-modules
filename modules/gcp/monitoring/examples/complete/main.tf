# Every input group exercised. In a root, these values live in envs/<env>.tfvars, not here.
module "alerts" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "orders"
    repo        = "orders-service"
    labels      = { team = "platform" }
  }
  name          = "alerts"
  name_override = null
  project_id    = "acme-prod"

  notify_emails   = { oncall = "oncall@example.com" }
  notify_channels = { slack = "projects/acme-prod/notificationChannels/1234567890" }

  alerts = {
    errors = {
      title         = "Requests are failing"
      query         = "sum(rate(run_googleapis_com:request_count{monitored_resource=\"cloud_run_revision\",response_code_class=\"5xx\"}[5m])) > 1"
      documentation = "Check the latest revision's logs, and roll back if it is new."
      severity      = "CRITICAL"
    }
    failed-jobs = {
      title                       = "A Cloud Run job failed"
      query                       = "sum by (job_name) (increase(run_googleapis_com:job_completed_execution_count{monitored_resource=\"cloud_run_job\",result=\"failed\"}[10m])) > 0"
      documentation               = "Read the failed execution's logs, then run the job again."
      for_seconds                 = 0
      evaluation_interval_seconds = 60
      auto_close_seconds          = 3600
    }
    queue-depth = {
      title           = "Orders are queueing"
      query           = "max(orders_queue_depth) > 100"
      documentation   = "Raise the worker's max_instances."
      severity        = "WARNING"
      validate_metric = false # the application has not sent it yet
      enabled         = true
    }
  }

  uptime_checks = {
    site = {
      host             = "www.example.com"
      path             = "/health"
      period_seconds   = 300
      timeout_seconds  = 10
      content          = "ok"
      certificate_days = 21
      documentation    = "Check the hosting status page, then the last deploy."
    }
  }

  dashboards = { overview = file("${path.module}/dashboard.json") }
}
