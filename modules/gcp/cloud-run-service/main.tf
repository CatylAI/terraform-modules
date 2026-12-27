module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "gcp-cloud-run-service"
  name_override = var.name_override
}

locals {
  ingress = (
    var.ingress.public.enabled ? "INGRESS_TRAFFIC_ALL" :
    var.ingress.internal_only ? "INGRESS_TRAFFIC_INTERNAL_ONLY" : "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"
  )
  revision_labels = var.revision_labels == null ? module.context.labels : var.revision_labels

  # Zero or one service, from whichever of the two blocks below holds it.
  services = concat(google_cloud_run_v2_service.this, google_cloud_run_v2_service.terraform_image)
}

# The service whose image the deploy pipeline owns (ADR-0019), the default.
#
# ignore_changes takes no variable, so a service whose image Terraform owns is a second block,
# terraform_image below (ADR-0035). The two differ only in count and ignore_changes; the gate holds
# the rest equal, so change both.
resource "google_cloud_run_v2_service" "this" {
  count = var.enabled && var.image_owner == "pipeline" ? 1 : 0

  project             = var.project_id
  name                = module.context.name
  location            = var.region
  description         = var.description
  labels              = module.context.labels
  ingress             = local.ingress
  deletion_protection = var.deletion_protection.enabled
  launch_stage        = var.sandboxes.enabled ? "BETA" : null # sandboxes are a Preview feature
  custom_audiences    = length(var.custom_audiences) > 0 ? var.custom_audiences : null

  # MS-5.3 opening: the service skips the run.invoker check and must authenticate every request
  # itself. An allUsers grant would do the same, but domain-restricted sharing forbids it (ADR-0020, ADR-0025).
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
    labels                           = length(local.revision_labels) > 0 ? local.revision_labels : null
    session_affinity                 = var.session_affinity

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
      image            = var.image
      command          = length(var.command) > 0 ? var.command : null
      args             = length(var.args) > 0 ? var.args : null
      sandbox_launcher = var.sandboxes.enabled ? true : null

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

      dynamic "volume_mounts" {
        for_each = var.secret_files
        content {
          name       = volume_mounts.key
          mount_path = volume_mounts.value.directory
        }
      }

      # Startup waits for dependencies; liveness only checks that the process answers.
      dynamic "startup_probe" {
        for_each = var.probes.startup.type == "none" ? [] : [var.probes.startup]
        content {
          period_seconds    = startup_probe.value.period_seconds
          timeout_seconds   = startup_probe.value.timeout_seconds
          failure_threshold = startup_probe.value.failure_threshold

          dynamic "http_get" {
            for_each = startup_probe.value.type == "http" ? [var.probes.path_deep] : []
            content {
              path = http_get.value
              port = var.port
            }
          }

          dynamic "tcp_socket" {
            for_each = startup_probe.value.type == "tcp" ? [var.port] : []
            content {
              port = tcp_socket.value
            }
          }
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

    # Each secret file is its own read-only volume, holding only that file.
    dynamic "volumes" {
      for_each = var.secret_files
      content {
        name = volumes.key
        secret {
          secret = volumes.value.secret
          items {
            path    = volumes.value.file
            version = volumes.value.version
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
      condition     = !var.unauthenticated.enabled || var.ingress.public.enabled || var.ingress.internal_only
      error_message = "unauthenticated.enabled needs ingress.public.enabled or ingress.internal_only (ADR-0025): behind the default ingress a load balancer could expose the service to the internet without either setting saying so."
    }
  }
}

# The same service with its image owned by Terraform (ADR-0035): a change to var.image is a rollout,
# and an image or client stamp somebody else deployed shows up in the plan. Keep it equal to this above.
resource "google_cloud_run_v2_service" "terraform_image" {
  count = var.enabled && var.image_owner == "terraform" ? 1 : 0

  project             = var.project_id
  name                = module.context.name
  location            = var.region
  description         = var.description
  labels              = module.context.labels
  ingress             = local.ingress
  deletion_protection = var.deletion_protection.enabled
  launch_stage        = var.sandboxes.enabled ? "BETA" : null # sandboxes are a Preview feature
  custom_audiences    = length(var.custom_audiences) > 0 ? var.custom_audiences : null

  # MS-5.3 opening: the service skips the run.invoker check and must authenticate every request
  # itself. An allUsers grant would do the same, but domain-restricted sharing forbids it (ADR-0020, ADR-0025).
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
    labels                           = length(local.revision_labels) > 0 ? local.revision_labels : null
    session_affinity                 = var.session_affinity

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
      image            = var.image
      command          = length(var.command) > 0 ? var.command : null
      args             = length(var.args) > 0 ? var.args : null
      sandbox_launcher = var.sandboxes.enabled ? true : null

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

      dynamic "volume_mounts" {
        for_each = var.secret_files
        content {
          name       = volume_mounts.key
          mount_path = volume_mounts.value.directory
        }
      }

      # Startup waits for dependencies; liveness only checks that the process answers.
      dynamic "startup_probe" {
        for_each = var.probes.startup.type == "none" ? [] : [var.probes.startup]
        content {
          period_seconds    = startup_probe.value.period_seconds
          timeout_seconds   = startup_probe.value.timeout_seconds
          failure_threshold = startup_probe.value.failure_threshold

          dynamic "http_get" {
            for_each = startup_probe.value.type == "http" ? [var.probes.path_deep] : []
            content {
              path = http_get.value
              port = var.port
            }
          }

          dynamic "tcp_socket" {
            for_each = startup_probe.value.type == "tcp" ? [var.port] : []
            content {
              port = tcp_socket.value
            }
          }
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

    # Each secret file is its own read-only volume, holding only that file.
    dynamic "volumes" {
      for_each = var.secret_files
      content {
        name = volumes.key
        secret {
          secret = volumes.value.secret
          items {
            path    = volumes.value.file
            version = volumes.value.version
          }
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
      condition     = !var.unauthenticated.enabled || var.ingress.public.enabled || var.ingress.internal_only
      error_message = "unauthenticated.enabled needs ingress.public.enabled or ingress.internal_only (ADR-0025): behind the default ingress a load balancer could expose the service to the internet without either setting saying so."
    }
  }
}

resource "google_cloud_run_v2_service_iam_member" "invoker" {
  for_each = var.enabled ? var.invokers : {}

  project  = var.project_id
  location = var.region
  name     = local.services[0].name
  role     = "roles/run.invoker"
  member   = each.value
}
