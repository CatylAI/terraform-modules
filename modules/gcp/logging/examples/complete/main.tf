# Every input group exercised. In a root, these values live in envs/<env>.tfvars, not here.
module "logging" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "orders"
    repo        = "orders-service"
    labels      = { team = "platform" }
  }
  name          = "logs"
  name_override = null
  project_id    = "acme-prod"

  default_retention_days = 30

  exclusions = {
    health-checks = {
      description = "Answered probes say nothing the uptime check does not."
      filter      = "httpRequest.requestUrl=~\"/(healthz|readyz)$\" AND httpRequest.status=200"
    }
    debug = {
      description = "One debug line in ten is enough to follow a problem."
      filter      = "severity=DEBUG"
      percent     = 90
    }
  }

  buckets = {
    audit = {
      description    = "Who changed an order, kept for a year."
      filter         = "jsonPayload.kind=\"audit\""
      retention_days = 365
      location       = "us-east1"
      analytics      = true
      kms_key_name   = "projects/acme-prod/locations/us-east1/keyRings/logs/cryptoKeys/logs"
    }
    errors = {
      description    = "Errors outlive the rest, and stay in _Default too."
      filter         = "severity>=ERROR"
      retention_days = 90
      exclusive      = false
    }
  }

  deletion_protection = { enabled = true }

  metrics = {
    payment_refused = {
      description = "Payments the provider refused."
      filter      = "resource.type=\"cloud_run_revision\" AND jsonPayload.event=\"payment.refused\""
      labels      = { reason = "EXTRACT(jsonPayload.reason)" }
    }
    import_seconds = {
      description     = "How long an import took."
      filter          = "resource.type=\"cloud_run_job\" AND jsonPayload.event=\"import.done\""
      value_extractor = "EXTRACT(jsonPayload.seconds)"
      unit            = "s"
    }
  }
}
