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
  custom_audiences    = length(var.custom_audiences) > 0 ? var.custom_audiences : null

  # MS-5.3 opening: the service skips the run.invoker check and must authenticate every request
  # itself. An allUsers grant would do the same, but domain-restricted sharing forbids it (ADR-0020).
  invoker_iam_disabled = var.unauthenticated.enabled

  # MS-5.6: enforce the project's Binary Authorization policy, or a named platform policy. The
  # policy itself lives in the project's root (ADR-0022).
  dynamic "binary_authorization" {
    for_each = var.binary_authorization.enabled ? [var.binary_authorization] : []
    content {
      use_default = binary_authorization.value.policy == null ? true : null
      policy      = binary_authorization.value.policy
    }
  }

  template {
    service_account                  = var.service_account
    execution_environment            = var.execution_environment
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
        period_seconds    = var.probes.startup.period_seconds
        timeout_seconds   = var.probes.startup.timeout_seconds
        failure_threshold = var.probes.startup.failure_threshold
        http_get {
          path = var.probes.path_deep
          port = var.port
        }
      }

      dynamic "liveness_probe" {
        for_each = var.probes.liveness.enabled ? [var.probes.liveness] : []
        content {
          period_seconds    = liveness_probe.value.period_seconds
          timeout_seconds   = liveness_probe.value.timeout_seconds
          failure_threshold = liveness_probe.value.failure_threshold
          http_get {
            path = var.probes.path
            port = var.port
          }
        }
      }
    }
  }

  lifecycle {
    # The deploy pipeline owns the running image (ADR-0019): var.image only seeds the first
    # revision. gcloud stamps client and client_version on every deploy.
    ignore_changes = [client, client_version, template[0].containers[0].image]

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
