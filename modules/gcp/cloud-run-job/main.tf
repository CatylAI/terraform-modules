module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "gcp-cloud-run-job"
  name_override = var.name_override
}

locals {
  execution_labels = var.execution_labels == null ? module.context.labels : var.execution_labels

  # Zero or one job, from whichever of the two blocks below holds it.
  jobs = concat(google_cloud_run_v2_job.this, google_cloud_run_v2_job.terraform_image)
}

# The job whose image the deploy pipeline owns (ADR-0019), the default.
#
# ignore_changes takes no variable, so a job whose image Terraform owns is a second block,
# terraform_image below (ADR-0035). The two differ only in count and ignore_changes; the gate holds
# the rest equal, so change both.
resource "google_cloud_run_v2_job" "this" {
  count = var.enabled && var.image_owner == "pipeline" ? 1 : 0

  project             = var.project_id
  name                = module.context.name
  location            = var.region
  labels              = module.context.labels
  deletion_protection = var.deletion_protection.enabled

  # Create or update starts an execution named <job>-<trigger>, and the apply fails if it does.
  run_execution_token = try(var.run_on_apply.trigger, null)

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
    task_count  = var.tasks.count
    parallelism = var.tasks.parallelism
    labels      = length(local.execution_labels) > 0 ? local.execution_labels : null

    template {
      service_account = var.service_account
      max_retries     = var.tasks.max_retries
      timeout         = "${var.tasks.timeout_seconds}s"
      encryption_key  = var.encryption.kms_key_name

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
        image   = var.image
        command = length(var.command) > 0 ? var.command : null
        args    = length(var.args) > 0 ? var.args : null

        resources {
          limits = {
            cpu    = var.resources.cpu
            memory = var.resources.memory
          }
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
  }

  dynamic "timeouts" {
    for_each = try(var.run_on_apply.wait_minutes, null) == null ? [] : ["${var.run_on_apply.wait_minutes}m"]
    content {
      create = timeouts.value
      update = timeouts.value
    }
  }

  lifecycle {
    # The deploy pipeline owns the image (ADR-0019): var.image only creates the job. gcloud stamps
    # client and client_version on every update.
    ignore_changes = [client, client_version, template[0].template[0].containers[0].image]

    precondition {
      condition     = can(regex("^[a-z]([-a-z0-9]{0,61}[a-z0-9])?$", module.context.name))
      error_message = "The job name must be at most 63 characters of lowercase letters, digits and hyphens, starting with a letter and not ending with a hyphen. Shorten name or context.component, or set a shorter context.name_prefix. When adopting an existing job, set name_override to its name (ADR-0013)."
    }
    precondition {
      condition     = var.run_on_apply == null || try(length(module.context.name) + length(var.run_on_apply.trigger) < 63, false)
      error_message = "The job name and run_on_apply.trigger must come to fewer than 63 characters together: Cloud Run names the execution <job>-<trigger>."
    }
  }
}

# The same job with its image owned by Terraform (ADR-0035): a change to var.image updates the job.
# Keep it equal to this above.
resource "google_cloud_run_v2_job" "terraform_image" {
  count = var.enabled && var.image_owner == "terraform" ? 1 : 0

  project             = var.project_id
  name                = module.context.name
  location            = var.region
  labels              = module.context.labels
  deletion_protection = var.deletion_protection.enabled

  # Create or update starts an execution named <job>-<trigger>, and the apply fails if it does.
  run_execution_token = try(var.run_on_apply.trigger, null)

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
    task_count  = var.tasks.count
    parallelism = var.tasks.parallelism
    labels      = length(local.execution_labels) > 0 ? local.execution_labels : null

    template {
      service_account = var.service_account
      max_retries     = var.tasks.max_retries
      timeout         = "${var.tasks.timeout_seconds}s"
      encryption_key  = var.encryption.kms_key_name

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
        image   = var.image
        command = length(var.command) > 0 ? var.command : null
        args    = length(var.args) > 0 ? var.args : null

        resources {
          limits = {
            cpu    = var.resources.cpu
            memory = var.resources.memory
          }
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
  }

  dynamic "timeouts" {
    for_each = try(var.run_on_apply.wait_minutes, null) == null ? [] : ["${var.run_on_apply.wait_minutes}m"]
    content {
      create = timeouts.value
      update = timeouts.value
    }
  }

  lifecycle {
    precondition {
      condition     = can(regex("^[a-z]([-a-z0-9]{0,61}[a-z0-9])?$", module.context.name))
      error_message = "The job name must be at most 63 characters of lowercase letters, digits and hyphens, starting with a letter and not ending with a hyphen. Shorten name or context.component, or set a shorter context.name_prefix. When adopting an existing job, set name_override to its name (ADR-0013)."
    }
    precondition {
      condition     = var.run_on_apply == null || try(length(module.context.name) + length(var.run_on_apply.trigger) < 63, false)
      error_message = "The job name and run_on_apply.trigger must come to fewer than 63 characters together: Cloud Run names the execution <job>-<trigger>."
    }
  }
}

resource "google_cloud_run_v2_job_iam_member" "invoker" {
  for_each = var.enabled ? var.invokers : {}

  project  = var.project_id
  location = var.region
  name     = local.jobs[0].name
  role     = "roles/run.invoker"
  member   = each.value
}

resource "google_cloud_run_v2_job_iam_member" "schedule" {
  count = var.enabled && var.schedule != null ? 1 : 0

  project  = var.project_id
  location = var.region
  name     = local.jobs[0].name
  role     = "roles/run.invoker"
  member   = "serviceAccount:${var.schedule.service_account}"
}

resource "google_cloud_scheduler_job" "this" {
  count = var.enabled && var.schedule != null ? 1 : 0

  project     = var.project_id
  region      = var.region
  name        = module.context.name
  description = "Starts the Cloud Run job ${module.context.name}."
  schedule    = var.schedule.cron
  time_zone   = var.schedule.time_zone
  paused      = var.schedule.paused

  retry_config {
    retry_count = var.schedule.retry_count
  }

  http_target {
    http_method = "POST"
    uri         = "https://run.googleapis.com/v2/${local.jobs[0].id}:run"

    # An access token, not an identity token: this calls the Cloud Run API, not a service URL.
    oauth_token {
      service_account_email = var.schedule.service_account
    }
  }

  depends_on = [google_cloud_run_v2_job_iam_member.schedule]
}
