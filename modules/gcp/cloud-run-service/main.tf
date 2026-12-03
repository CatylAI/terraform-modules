module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "gcp-cloud-run-service"
  name_override = var.name_override
}

resource "google_cloud_run_v2_service" "this" {
  count = var.enabled ? 1 : 0

  project             = var.project_id
  name                = module.context.name
  location            = var.region
  labels              = module.context.labels
  ingress             = var.ingress.public.enabled ? "INGRESS_TRAFFIC_ALL" : "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"
  deletion_protection = var.deletion_protection.enabled

  template {
    service_account                  = var.service_account
    execution_environment            = "EXECUTION_ENVIRONMENT_GEN2"
    timeout                          = "${var.request_timeout_seconds}s"
    max_instance_request_concurrency = var.scaling.concurrency
    encryption_key                   = var.encryption.kms_key_name
    labels                           = module.context.labels

    scaling {
      min_instance_count = var.scaling.min_instances
      max_instance_count = var.scaling.max_instances
    }

    dynamic "vpc_access" {
      for_each = var.vpc_access == null ? [] : [var.vpc_access]
      content {
        egress = vpc_access.value.egress
        network_interfaces {
          network    = vpc_access.value.network
          subnetwork = vpc_access.value.subnetwork
        }
      }
    }

    containers {
      image = var.image

      ports {
        container_port = var.port
      }

      resources {
        limits = {
          cpu    = var.resources.cpu
          memory = var.resources.memory
        }
        cpu_idle          = var.resources.cpu_idle
        startup_cpu_boost = var.resources.startup_cpu_boost
      }

      dynamic "env" {
        for_each = var.env
        content {
          name  = env.key
          value = env.value
        }
      }

      dynamic "env" {
        for_each = var.secret_env
        content {
          name = env.key
          value_source {
            secret_key_ref {
              secret  = env.value.secret
              version = env.value.version
            }
          }
        }
      }

      # Startup waits for dependencies; liveness only checks that the process answers.
      startup_probe {
        period_seconds    = 5
        timeout_seconds   = 3
        failure_threshold = 24
        http_get {
          path = var.probes.path_deep
          port = var.port
        }
      }

      liveness_probe {
        period_seconds    = 30
        timeout_seconds   = 5
        failure_threshold = 3
        http_get {
          path = var.probes.path
          port = var.port
        }
      }
    }
  }

  lifecycle {
    precondition {
      condition     = can(regex("^[a-z]([-a-z0-9]{0,47}[a-z0-9])?$", module.context.name))
      error_message = "The service name must be at most 49 characters of lowercase letters, digits and hyphens, starting with a letter and not ending with a hyphen. Shorten name or context.component, or set a shorter context.name_prefix. When adopting an existing service, set name_override to its name (ADR-0013)."
    }
    precondition {
      condition     = !var.unauthenticated.enabled || var.ingress.public.enabled
      error_message = "unauthenticated.enabled needs ingress.public.enabled: an unauthenticated service behind internal ingress is unreachable to the callers it is meant for."
    }
  }
}

resource "google_cloud_run_v2_service_iam_member" "invoker" {
  for_each = var.enabled ? var.invokers : {}

  project  = var.project_id
  location = var.region
  name     = google_cloud_run_v2_service.this[0].name
  role     = "roles/run.invoker"
  member   = each.value
}

# MS-5.3: the justification sits in var.unauthenticated and the caller's tfvars.
resource "google_cloud_run_v2_service_iam_member" "public" {
  count = var.enabled && var.unauthenticated.enabled ? 1 : 0

  project  = var.project_id
  location = var.region
  name     = google_cloud_run_v2_service.this[0].name
  role     = "roles/run.invoker"
  member   = "allUsers"
}
