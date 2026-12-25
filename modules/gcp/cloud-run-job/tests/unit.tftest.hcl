mock_provider "google" {
  mock_resource "google_cloud_run_v2_job" {
    override_during = plan
    defaults = {
      id = "projects/acme-uat/locations/us-east1/jobs/acme-uat-orders-cleanup"
    }
  }
  mock_resource "google_cloud_scheduler_job" {
    override_during = plan
    defaults = {
      id = "projects/acme-uat/locations/us-east1/jobs/acme-uat-orders-cleanup"
    }
  }
}

variables {
  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name            = "cleanup"
  project_id      = "acme-uat"
  region          = "us-east1"
  image           = "us-east1-docker.pkg.dev/acme-uat/apps/orders@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  service_account = "acme-uat-orders-cleanup@acme-uat.iam.gserviceaccount.com"
}

run "job_secure_defaults" {
  command = plan

  assert {
    condition     = google_cloud_run_v2_job.this[0].name == "acme-uat-orders-cleanup" && google_cloud_run_v2_job.this[0].project == "acme-uat" && google_cloud_run_v2_job.this[0].location == "us-east1"
    error_message = "job name must follow <tenant>-<environment>-<component>-<name>, in project_id and region."
  }
  assert {
    condition     = google_cloud_run_v2_job.this[0].template[0].template[0].service_account == "acme-uat-orders-cleanup@acme-uat.iam.gserviceaccount.com"
    error_message = "the job must run as service_account."
  }
  assert {
    condition     = google_cloud_run_v2_job.this[0].deletion_protection == true
    error_message = "the job must be deletion-protected by default."
  }
  assert {
    condition     = length(google_cloud_run_v2_job.this[0].binary_authorization) == 1 && google_cloud_run_v2_job.this[0].binary_authorization[0].use_default == true && google_cloud_run_v2_job.this[0].binary_authorization[0].policy == null
    error_message = "Binary Authorization must enforce the project's default policy by default (MS-5.6, ADR-0022)."
  }
  assert {
    condition     = length(google_cloud_scheduler_job.this) == 0 && length(google_cloud_run_v2_job_iam_member.schedule) == 0 && length(google_cloud_run_v2_job_iam_member.invoker) == 0
    error_message = "nothing may start the job by default."
  }
  assert {
    condition     = length(google_cloud_run_v2_job.this[0].template[0].template[0].vpc_access) == 0 && google_cloud_run_v2_job.this[0].template[0].template[0].encryption_key == null
    error_message = "no VPC access and Google-managed encryption by default."
  }
}

run "task_defaults" {
  command = plan

  assert {
    condition     = google_cloud_run_v2_job.this[0].template[0].task_count == 1 && google_cloud_run_v2_job.this[0].template[0].template[0].max_retries == 1 && google_cloud_run_v2_job.this[0].template[0].template[0].timeout == "600s"
    error_message = "one task, one retry and a 10 minute limit by default."
  }
  assert {
    condition     = google_cloud_run_v2_job.this[0].template[0].template[0].containers[0].resources[0].limits["cpu"] == "1" && google_cloud_run_v2_job.this[0].template[0].template[0].containers[0].resources[0].limits["memory"] == "512Mi"
    error_message = "1 CPU and 512Mi by default."
  }
  assert {
    condition     = google_cloud_run_v2_job.this[0].template[0].template[0].containers[0].command == null && google_cloud_run_v2_job.this[0].template[0].template[0].containers[0].args == null && length(google_cloud_run_v2_job.this[0].template[0].template[0].containers[0].env) == 0 && length(google_cloud_run_v2_job.this[0].template[0].template[0].containers[0].volume_mounts) == 0 && length(google_cloud_run_v2_job.this[0].template[0].template[0].volumes) == 0
    error_message = "the image's own entrypoint, no environment and nothing mounted by default."
  }
}

run "schedule_defaults" {
  command = plan
  variables {
    schedule = { cron = "0 3 * * *", service_account = "acme-uat-orders-scheduler@acme-uat.iam.gserviceaccount.com" }
  }

  assert {
    condition     = google_cloud_scheduler_job.this[0].name == "acme-uat-orders-cleanup" && google_cloud_scheduler_job.this[0].region == "us-east1" && google_cloud_scheduler_job.this[0].schedule == "0 3 * * *" && google_cloud_scheduler_job.this[0].time_zone == "Etc/UTC" && google_cloud_scheduler_job.this[0].paused == false && google_cloud_scheduler_job.this[0].retry_config[0].retry_count == 3
    error_message = "a schedule is active, in UTC, with three retries of a failed start by default."
  }
  assert {
    condition     = google_cloud_scheduler_job.this[0].http_target[0].uri == "https://run.googleapis.com/v2/projects/acme-uat/locations/us-east1/jobs/acme-uat-orders-cleanup:run" && google_cloud_scheduler_job.this[0].http_target[0].http_method == "POST"
    error_message = "the schedule must call this job's run method."
  }
  assert {
    condition     = google_cloud_scheduler_job.this[0].http_target[0].oauth_token[0].service_account_email == "acme-uat-orders-scheduler@acme-uat.iam.gserviceaccount.com" && length(google_cloud_scheduler_job.this[0].http_target[0].oidc_token) == 0
    error_message = "the schedule must authenticate with an access token of its own account."
  }
  assert {
    condition     = google_cloud_run_v2_job_iam_member.schedule[0].role == "roles/run.invoker" && google_cloud_run_v2_job_iam_member.schedule[0].member == "serviceAccount:acme-uat-orders-scheduler@acme-uat.iam.gserviceaccount.com" && google_cloud_run_v2_job_iam_member.schedule[0].name == "acme-uat-orders-cleanup"
    error_message = "the schedule's account may start this job only."
  }
}

run "schedule_overrides" {
  command = plan
  variables {
    schedule = { cron = "*/15 * * * 1-5", service_account = "acme-uat-orders-scheduler@acme-uat.iam.gserviceaccount.com", time_zone = "America/New_York", paused = true, retry_count = 0 }
  }

  assert {
    condition     = google_cloud_scheduler_job.this[0].time_zone == "America/New_York" && google_cloud_scheduler_job.this[0].paused == true && google_cloud_scheduler_job.this[0].retry_config[0].retry_count == 0
    error_message = "schedule settings must be passed through."
  }
}

run "invokers" {
  command = plan
  variables {
    invokers = { deploy = "serviceAccount:deploy@acme-uat.iam.gserviceaccount.com" }
  }

  assert {
    condition     = google_cloud_run_v2_job_iam_member.invoker["deploy"].role == "roles/run.invoker" && google_cloud_run_v2_job_iam_member.invoker["deploy"].member == "serviceAccount:deploy@acme-uat.iam.gserviceaccount.com"
    error_message = "each invoker gets roles/run.invoker on the job."
  }
}

run "container_configuration" {
  command = plan
  variables {
    command    = ["python3"]
    args       = ["-m", "orders.cleanup"]
    env        = { LOG_LEVEL = "info" }
    secret_env = { DATABASE_URL = { secret = "acme-uat-orders-db-dsn" } }
    secret_files = {
      config = { secret = "acme-uat-orders-config", version = "3", directory = "/etc/orders", file = "config.yaml" }
    }
  }

  assert {
    condition     = join(" ", concat(google_cloud_run_v2_job.this[0].template[0].template[0].containers[0].command, google_cloud_run_v2_job.this[0].template[0].template[0].containers[0].args)) == "python3 -m orders.cleanup"
    error_message = "command and args must be passed through in order."
  }
  assert {
    condition     = length([for e in google_cloud_run_v2_job.this[0].template[0].template[0].containers[0].env : e if e.name == "LOG_LEVEL" && e.value == "info"]) == 1
    error_message = "env must become plain environment variables."
  }
  assert {
    condition     = length([for e in google_cloud_run_v2_job.this[0].template[0].template[0].containers[0].env : e if e.name == "DATABASE_URL" && e.value_source[0].secret_key_ref[0].secret == "acme-uat-orders-db-dsn" && e.value_source[0].secret_key_ref[0].version == "latest"]) == 1
    error_message = "secret_env must read Secret Manager references, latest version by default."
  }
  assert {
    condition     = one(google_cloud_run_v2_job.this[0].template[0].template[0].containers[0].volume_mounts).mount_path == "/etc/orders" && one(google_cloud_run_v2_job.this[0].template[0].template[0].volumes).secret[0].secret == "acme-uat-orders-config" && one(one(google_cloud_run_v2_job.this[0].template[0].template[0].volumes).secret[0].items).path == "config.yaml" && one(one(google_cloud_run_v2_job.this[0].template[0].template[0].volumes).secret[0].items).version == "3"
    error_message = "secret_files must mount one file from one secret version."
  }
}

run "execution_configuration" {
  command = plan
  variables {
    resources            = { cpu = "2", memory = "2Gi" }
    tasks                = { count = 4, parallelism = 2, max_retries = 0, timeout_seconds = 3600 }
    vpc_access           = { network = "projects/acme-uat/global/networks/acme-uat-orders-main", subnetwork = "projects/acme-uat/regions/us-east1/subnetworks/acme-uat-orders-main-run" }
    encryption           = { kms_key_name = "projects/acme-uat/locations/us-east1/keyRings/run/cryptoKeys/orders" }
    binary_authorization = { policy = "projects/acme-uat/platforms/cloudRun/attested" }
    deletion_protection  = { enabled = false }
  }

  assert {
    condition     = google_cloud_run_v2_job.this[0].template[0].task_count == 4 && google_cloud_run_v2_job.this[0].template[0].parallelism == 2 && google_cloud_run_v2_job.this[0].template[0].template[0].max_retries == 0 && google_cloud_run_v2_job.this[0].template[0].template[0].timeout == "3600s"
    error_message = "tasks must be passed through."
  }
  assert {
    condition     = google_cloud_run_v2_job.this[0].template[0].template[0].containers[0].resources[0].limits["cpu"] == "2" && google_cloud_run_v2_job.this[0].template[0].template[0].containers[0].resources[0].limits["memory"] == "2Gi"
    error_message = "resources must be passed through."
  }
  assert {
    condition     = google_cloud_run_v2_job.this[0].template[0].template[0].vpc_access[0].egress == "PRIVATE_RANGES_ONLY" && google_cloud_run_v2_job.this[0].template[0].template[0].vpc_access[0].network_interfaces[0].subnetwork == "projects/acme-uat/regions/us-east1/subnetworks/acme-uat-orders-main-run"
    error_message = "vpc_access must route private ranges through the subnet by default."
  }
  assert {
    condition     = google_cloud_run_v2_job.this[0].template[0].template[0].encryption_key == "projects/acme-uat/locations/us-east1/keyRings/run/cryptoKeys/orders" && google_cloud_run_v2_job.this[0].binary_authorization[0].policy == "projects/acme-uat/platforms/cloudRun/attested" && google_cloud_run_v2_job.this[0].binary_authorization[0].use_default == null && google_cloud_run_v2_job.this[0].deletion_protection == false
    error_message = "encryption, policy and deletion protection must be passed through."
  }
}

run "binary_authorization_can_be_switched_off" {
  command = plan
  variables {
    binary_authorization = { enabled = false }
  }

  assert {
    condition     = length(google_cloud_run_v2_job.this[0].binary_authorization) == 0
    error_message = "enabled = false must stop enforcement."
  }
}

run "labels" {
  command = plan

  assert {
    condition     = google_cloud_run_v2_job.this[0].labels["managed-by"] == "terraform" && google_cloud_run_v2_job.this[0].labels["module"] == "gcp-cloud-run-job" && google_cloud_run_v2_job.this[0].labels["environment"] == "uat" && google_cloud_run_v2_job.this[0].template[0].labels["component"] == "orders"
    error_message = "the job and its executions must carry the standard labels."
  }
}

run "outputs" {
  command = plan
  variables {
    schedule = { cron = "0 3 * * *", service_account = "acme-uat-orders-scheduler@acme-uat.iam.gserviceaccount.com" }
  }

  assert {
    condition     = output.name == "acme-uat-orders-cleanup" && output.id == "projects/acme-uat/locations/us-east1/jobs/acme-uat-orders-cleanup" && output.service_account == "acme-uat-orders-cleanup@acme-uat.iam.gserviceaccount.com" && output.schedule_id != null
    error_message = "outputs must describe the job and its schedule."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables {
    enabled  = false
    schedule = { cron = "0 3 * * *", service_account = "acme-uat-orders-scheduler@acme-uat.iam.gserviceaccount.com" }
    invokers = { deploy = "serviceAccount:deploy@acme-uat.iam.gserviceaccount.com" }
  }

  assert {
    condition     = length(google_cloud_run_v2_job.this) == 0 && length(google_cloud_scheduler_job.this) == 0 && length(google_cloud_run_v2_job_iam_member.invoker) == 0 && length(google_cloud_run_v2_job_iam_member.schedule) == 0
    error_message = "enabled = false must create nothing."
  }
  assert {
    condition     = output.name == null && output.id == null && output.service_account == null && output.schedule_id == null
    error_message = "outputs must be null when disabled."
  }
}

run "adopts_existing_name" {
  command = plan
  variables {
    name_override = "legacy-cleanup"
  }

  assert {
    condition     = google_cloud_run_v2_job.this[0].name == "legacy-cleanup"
    error_message = "name_override must be used verbatim."
  }
}

run "rejects_image_without_tag_or_digest" {
  command = plan
  variables {
    image = "us-east1-docker.pkg.dev/acme-uat/apps/orders"
  }
  expect_failures = [var.image]
}

run "rejects_default_compute_service_account" {
  command = plan
  variables {
    service_account = "123456789-compute@developer.gserviceaccount.com"
  }
  expect_failures = [var.service_account]
}

run "rejects_invalid_project_id" {
  command = plan
  variables {
    project_id = "Acme"
  }
  expect_failures = [var.project_id]
}

run "rejects_invalid_region" {
  command = plan
  variables {
    region = "us-east1-b"
  }
  expect_failures = [var.region]
}

run "rejects_invalid_env_name" {
  command = plan
  variables {
    env = { "1BAD" = "x" }
  }
  expect_failures = [var.env]
}

run "rejects_invalid_secret_version" {
  command = plan
  variables {
    secret_env = { TOKEN = { secret = "s", version = "newest" } }
  }
  expect_failures = [var.secret_env]
}

run "rejects_invalid_secret_file_version" {
  command = plan
  variables {
    secret_files = { a = { secret = "s", version = "newest", directory = "/etc/a", file = "a" } }
  }
  expect_failures = [var.secret_files]
}

run "rejects_secret_file_at_root" {
  command = plan
  variables {
    secret_files = { a = { secret = "s", directory = "/", file = "a" } }
  }
  expect_failures = [var.secret_files]
}

run "rejects_two_secret_files_in_one_directory" {
  command = plan
  variables {
    secret_files = { a = { secret = "s", directory = "/etc/a", file = "a" }, b = { secret = "s", directory = "/etc/a", file = "b" } }
  }
  expect_failures = [var.secret_files]
}

run "rejects_invalid_resources" {
  command = plan
  variables {
    resources = { cpu = "3" }
  }
  expect_failures = [var.resources]
}

run "rejects_zero_tasks" {
  command = plan
  variables {
    tasks = { count = 0 }
  }
  expect_failures = [var.tasks]
}

run "rejects_parallelism_above_count" {
  command = plan
  variables {
    tasks = { count = 2, parallelism = 3 }
  }
  expect_failures = [var.tasks]
}

run "rejects_timeout_above_a_day" {
  command = plan
  variables {
    tasks = { timeout_seconds = 90000 }
  }
  expect_failures = [var.tasks]
}

run "rejects_six_field_cron" {
  command = plan
  variables {
    schedule = { cron = "0 0 3 * * *", service_account = "acme-uat-orders-scheduler@acme-uat.iam.gserviceaccount.com" }
  }
  expect_failures = [var.schedule]
}

run "rejects_schedule_account_of_another_project" {
  command = plan
  variables {
    schedule = { cron = "0 3 * * *", service_account = "scheduler@acme-prod.iam.gserviceaccount.com" }
  }
  expect_failures = [var.schedule]
}

run "rejects_too_many_schedule_retries" {
  command = plan
  variables {
    schedule = { cron = "0 3 * * *", service_account = "acme-uat-orders-scheduler@acme-uat.iam.gserviceaccount.com", retry_count = 6 }
  }
  expect_failures = [var.schedule]
}

run "rejects_all_users_invoker" {
  command = plan
  variables {
    invokers = { all = "allUsers" }
  }
  expect_failures = [var.invokers]
}

run "rejects_invalid_vpc_egress" {
  command = plan
  variables {
    vpc_access = { network = "n", subnetwork = "s", egress = "SOME" }
  }
  expect_failures = [var.vpc_access]
}

run "rejects_invalid_kms_key" {
  command = plan
  variables {
    encryption = { kms_key_name = "my-key" }
  }
  expect_failures = [var.encryption]
}

run "rejects_malformed_binary_authorization_policy" {
  command = plan
  variables {
    binary_authorization = { policy = "attested" }
  }
  expect_failures = [var.binary_authorization]
}

run "rejects_binary_authorization_policy_when_disabled" {
  command = plan
  variables {
    binary_authorization = { enabled = false, policy = "projects/acme-uat/platforms/cloudRun/attested" }
  }
  expect_failures = [var.binary_authorization]
}

run "rejects_job_name_too_long" {
  command = plan
  variables {
    name = "a-very-long-job-name-that-goes-well-past-the-limit-of-the-service"
  }
  expect_failures = [google_cloud_run_v2_job.this[0]]
}
