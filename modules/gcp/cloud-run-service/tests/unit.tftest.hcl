mock_provider "google" {
  mock_resource "google_cloud_run_v2_service" {
    override_during = plan
    defaults = {
      id  = "projects/acme-uat/locations/us-east1/services/acme-uat-orders-api"
      uri = "https://acme-uat-orders-api-abc123-ue.a.run.app"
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
  name            = "api"
  project_id      = "acme-uat"
  region          = "us-east1"
  image           = "us-east1-docker.pkg.dev/acme-uat/apps/orders@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  service_account = "acme-uat-orders-api@acme-uat.iam.gserviceaccount.com"
}

run "service_secure_defaults" {
  command = plan

  assert {
    condition     = google_cloud_run_v2_service.this[0].name == "acme-uat-orders-api" && google_cloud_run_v2_service.this[0].project == "acme-uat" && google_cloud_run_v2_service.this[0].location == "us-east1"
    error_message = "service name must follow <tenant>-<environment>-<component>-<name>, in project_id and region."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].ingress == "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"
    error_message = "ingress is internal plus load balancer by default."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].invoker_iam_disabled == false && length(google_cloud_run_v2_service_iam_member.invoker) == 0
    error_message = "the invoker check stays on and nobody may invoke the service by default."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].service_account == "acme-uat-orders-api@acme-uat.iam.gserviceaccount.com"
    error_message = "the service must run as service_account."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].deletion_protection == true
    error_message = "the service must be deletion-protected by default."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].scaling[0].min_instance_count == 0 && google_cloud_run_v2_service.this[0].template[0].scaling[0].max_instance_count == 10
    error_message = "scaling is 0 to 10 instances by default (MS-14.2)."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].execution_environment == "EXECUTION_ENVIRONMENT_GEN2" && google_cloud_run_v2_service.this[0].template[0].timeout == "60s"
    error_message = "gen2 execution environment and a 60s request timeout by default."
  }
  assert {
    condition     = length(google_cloud_run_v2_service.this[0].binary_authorization) == 1 && google_cloud_run_v2_service.this[0].binary_authorization[0].use_default == true && google_cloud_run_v2_service.this[0].binary_authorization[0].policy == null
    error_message = "Binary Authorization must enforce the project's default policy by default (MS-5.6, ADR-0022)."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].encryption_key == null
    error_message = "Google-managed encryption by default: no customer-managed key unless encryption.kms_key_name is set."
  }
}

run "container_defaults" {
  command = plan

  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].containers[0].image == "us-east1-docker.pkg.dev/acme-uat/apps/orders@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
    error_message = "the image must be passed through."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].containers[0].ports[0].container_port == 8080
    error_message = "the container listens on 8080 by default."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].containers[0].resources[0].limits["cpu"] == "1" && google_cloud_run_v2_service.this[0].template[0].containers[0].resources[0].limits["memory"] == "512Mi" && google_cloud_run_v2_service.this[0].template[0].containers[0].resources[0].cpu_idle == true
    error_message = "1 CPU, 512Mi, CPU billed only during requests, by default."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].containers[0].startup_probe[0].http_get[0].path == "/health?deep=true" && google_cloud_run_v2_service.this[0].template[0].containers[0].liveness_probe[0].http_get[0].path == "/health"
    error_message = "startup probes /health?deep=true and liveness probes /health by default."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].containers[0].startup_probe[0].period_seconds == 5 && google_cloud_run_v2_service.this[0].template[0].containers[0].startup_probe[0].failure_threshold == 24 && google_cloud_run_v2_service.this[0].template[0].containers[0].liveness_probe[0].period_seconds == 30
    error_message = "startup polls every 5s up to 24 times, liveness every 30s, by default."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].custom_audiences == null
    error_message = "no custom audiences by default."
  }
}

run "optional_features_off_by_default" {
  command = plan

  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].containers[0].command == null && google_cloud_run_v2_service.this[0].template[0].containers[0].args == null
    error_message = "the image's own entrypoint and arguments must be used by default."
  }
  assert {
    condition     = length(google_cloud_run_v2_service.this[0].template[0].volumes) == 0 && length(google_cloud_run_v2_service.this[0].template[0].containers[0].volume_mounts) == 0
    error_message = "nothing is mounted by default."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].session_affinity == false
    error_message = "session affinity is off by default."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].containers[0].sandbox_launcher == null
    error_message = "the container must not be able to launch sandboxes by default."
  }
}

run "command_and_args" {
  command = plan
  variables {
    command = ["python3"]
    args    = ["-m", "orders", "--port", "8080"]
  }

  assert {
    condition     = join(" ", concat(google_cloud_run_v2_service.this[0].template[0].containers[0].command, google_cloud_run_v2_service.this[0].template[0].containers[0].args)) == "python3 -m orders --port 8080"
    error_message = "command and args must be passed through in order."
  }
}

run "secret_files" {
  command = plan
  variables {
    secret_files = {
      config = { secret = "acme-uat-orders-gateway-config", directory = "/etc/gateway", file = "config.yaml" }
      ca     = { secret = "acme-uat-orders-ca", version = "3", directory = "/etc/ca", file = "ca.pem" }
    }
  }

  assert {
    condition     = tomap({ for m in google_cloud_run_v2_service.this[0].template[0].containers[0].volume_mounts : m.name => m.mount_path }) == tomap({ config = "/etc/gateway", ca = "/etc/ca" })
    error_message = "each secret file must be mounted at its directory."
  }
  assert {
    condition = tomap({ for v in google_cloud_run_v2_service.this[0].template[0].volumes : v.name => "${v.secret[0].secret}/${one(v.secret[0].items).version}/${one(v.secret[0].items).path}" }) == tomap({
      config = "acme-uat-orders-gateway-config/latest/config.yaml"
      ca     = "acme-uat-orders-ca/3/ca.pem"
    })
    error_message = "each volume must hold its one file, at the latest version by default."
  }
}

run "session_affinity" {
  command = plan
  variables { session_affinity = true }

  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].session_affinity == true
    error_message = "session_affinity must be passed through."
  }
}

run "sandboxes" {
  command = plan
  variables { sandboxes = { enabled = true } }

  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].containers[0].sandbox_launcher == true && google_cloud_run_v2_service.this[0].launch_stage == "BETA" && google_cloud_run_v2_service.this[0].template[0].execution_environment == "EXECUTION_ENVIRONMENT_GEN2"
    error_message = "sandboxes need the launcher, the BETA launch stage and gen2."
  }
}

run "internal_only_self_authenticating" {
  command = plan
  variables {
    ingress         = { internal_only = true }
    unauthenticated = { enabled = true, justification = "The gateway checks its own virtual key on every request." }
  }

  assert {
    condition     = google_cloud_run_v2_service.this[0].ingress == "INGRESS_TRAFFIC_INTERNAL_ONLY" && google_cloud_run_v2_service.this[0].invoker_iam_disabled == true
    error_message = "an internal-only service may authenticate requests itself (ADR-0025)."
  }
}

run "adopted_service_shape" {
  command = plan
  variables {
    probes = {
      path_deep = "/api/health"
      startup   = { period_seconds = 10, timeout_seconds = 1, failure_threshold = 3 }
      liveness  = { enabled = false }
    }
    custom_audiences      = ["studio-push"]
    execution_environment = null
  }

  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].containers[0].startup_probe[0].http_get[0].path == "/api/health" && google_cloud_run_v2_service.this[0].template[0].containers[0].startup_probe[0].period_seconds == 10 && google_cloud_run_v2_service.this[0].template[0].containers[0].startup_probe[0].timeout_seconds == 1 && google_cloud_run_v2_service.this[0].template[0].containers[0].startup_probe[0].failure_threshold == 3
    error_message = "startup probe path and timings must follow probes."
  }
  assert {
    condition     = length(google_cloud_run_v2_service.this[0].template[0].containers[0].liveness_probe) == 0
    error_message = "probes.liveness.enabled = false must drop the liveness probe."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].custom_audiences == tolist(["studio-push"])
    error_message = "custom_audiences must be passed through."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].execution_environment == null
    error_message = "execution_environment = null must leave the choice to Cloud Run."
  }
}

run "rejects_bad_probe_timings" {
  command = plan
  variables {
    probes = { startup = { period_seconds = 2, timeout_seconds = 5 } }
  }
  expect_failures = [var.probes]
}

run "rejects_bad_execution_environment" {
  command = plan
  variables { execution_environment = "GEN3" }
  expect_failures = [var.execution_environment]
}

run "rejects_empty_custom_audience" {
  command = plan
  variables { custom_audiences = [" "] }
  expect_failures = [var.custom_audiences]
}

run "env_and_secret_env" {
  command = plan
  variables {
    env        = { LOG_LEVEL = "info" }
    secret_env = { DATABASE_URL = { secret = "acme-uat-orders-db-dsn" } }
  }

  assert {
    condition     = length([for e in google_cloud_run_v2_service.this[0].template[0].containers[0].env : e if e.name == "LOG_LEVEL" && e.value == "info"]) == 1
    error_message = "env must become plain environment variables."
  }
  assert {
    condition     = length([for e in google_cloud_run_v2_service.this[0].template[0].containers[0].env : e if e.name == "DATABASE_URL" && e.value_source[0].secret_key_ref[0].secret == "acme-uat-orders-db-dsn" && e.value_source[0].secret_key_ref[0].version == "latest"]) == 1
    error_message = "secret_env must read Secret Manager references, latest version by default."
  }
}

run "public_webhook" {
  command = plan
  variables {
    ingress         = { public = { enabled = true, justification = "GitHub webhooks reach the service from the internet." } }
    unauthenticated = { enabled = true, justification = "GitHub cannot send an identity token; the service verifies each signature." }
  }

  assert {
    condition     = google_cloud_run_v2_service.this[0].ingress == "INGRESS_TRAFFIC_ALL"
    error_message = "a justified public ingress must accept internet traffic."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].invoker_iam_disabled == true
    error_message = "a justified unauthenticated service turns the invoker check off."
  }
}

run "invokers" {
  command = plan
  variables {
    invokers = { scheduler = "serviceAccount:acme-uat-scheduler@acme-uat.iam.gserviceaccount.com" }
  }

  assert {
    condition     = google_cloud_run_v2_service_iam_member.invoker["scheduler"].member == "serviceAccount:acme-uat-scheduler@acme-uat.iam.gserviceaccount.com" && google_cloud_run_v2_service_iam_member.invoker["scheduler"].role == "roles/run.invoker"
    error_message = "invokers are granted roles/run.invoker, keyed by name."
  }
}

run "labels" {
  command = plan
  variables {
    context = { tenant = "acme", environment = "uat", component = "orders", repo = "orders-service", labels = { team = "platform" } }
  }

  assert {
    condition     = google_cloud_run_v2_service.this[0].labels["module"] == "gcp-cloud-run-service" && google_cloud_run_v2_service.this[0].labels["managed-by"] == "terraform" && google_cloud_run_v2_service.this[0].labels["team"] == "platform"
    error_message = "labels must be applied to the service (MS-3.4)."
  }
}

run "outputs" {
  command = plan

  assert {
    condition     = output.name == "acme-uat-orders-api" && output.id == "projects/acme-uat/locations/us-east1/services/acme-uat-orders-api" && output.uri == "https://acme-uat-orders-api-abc123-ue.a.run.app" && output.service_account == "acme-uat-orders-api@acme-uat.iam.gserviceaccount.com"
    error_message = "outputs must describe the service."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables {
    enabled  = false
    invokers = { scheduler = "serviceAccount:acme-uat-scheduler@acme-uat.iam.gserviceaccount.com" }
  }

  assert {
    condition     = length(google_cloud_run_v2_service.this) == 0 && length(google_cloud_run_v2_service_iam_member.invoker) == 0
    error_message = "enabled = false must create nothing."
  }
  assert {
    condition     = output.name == null && output.id == null && output.uri == null && output.service_account == null
    error_message = "every output must be null when disabled."
  }
}

run "adopts_existing_name" {
  command = plan
  variables { name_override = "legacy-api" }

  assert {
    condition     = google_cloud_run_v2_service.this[0].name == "legacy-api"
    error_message = "name_override must be used verbatim."
  }
}

run "complete_configuration" {
  command = plan
  variables {
    image                   = "us-east1-docker.pkg.dev/acme-uat/apps/orders:1.4.2"
    port                    = 3000
    resources               = { cpu = "2", memory = "2Gi", cpu_idle = false, startup_cpu_boost = false }
    scaling                 = { min_instances = 1, max_instances = 50, concurrency = 40 }
    probes                  = { path = "/livez", path_deep = "/readyz" }
    vpc_access              = { network = "projects/acme-uat/global/networks/acme-uat-orders-main", subnetwork = "projects/acme-uat/regions/us-east1/subnetworks/acme-uat-orders-main-run", egress = "ALL_TRAFFIC" }
    request_timeout_seconds = 300
    encryption              = { kms_key_name = "projects/acme-uat/locations/us-east1/keyRings/run/cryptoKeys/orders" }
    deletion_protection     = { enabled = false }
  }

  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].containers[0].ports[0].container_port == 3000 && google_cloud_run_v2_service.this[0].template[0].containers[0].resources[0].limits["memory"] == "2Gi" && google_cloud_run_v2_service.this[0].template[0].containers[0].resources[0].cpu_idle == false
    error_message = "port and resources must be passed through."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].scaling[0].min_instance_count == 1 && google_cloud_run_v2_service.this[0].template[0].scaling[0].max_instance_count == 50 && google_cloud_run_v2_service.this[0].template[0].max_instance_request_concurrency == 40
    error_message = "scaling must be passed through."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].containers[0].liveness_probe[0].http_get[0].path == "/livez" && google_cloud_run_v2_service.this[0].template[0].containers[0].startup_probe[0].http_get[0].port == 3000
    error_message = "probe paths and the port must be passed through."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].vpc_access[0].egress == "ALL_TRAFFIC" && google_cloud_run_v2_service.this[0].template[0].vpc_access[0].network_interfaces[0].subnetwork == "projects/acme-uat/regions/us-east1/subnetworks/acme-uat-orders-main-run"
    error_message = "vpc_access must route egress through the subnet."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].timeout == "300s" && google_cloud_run_v2_service.this[0].template[0].encryption_key == "projects/acme-uat/locations/us-east1/keyRings/run/cryptoKeys/orders" && google_cloud_run_v2_service.this[0].deletion_protection == false
    error_message = "timeout, encryption and deletion protection must be passed through."
  }
}

run "binary_authorization_named_policy" {
  command = plan
  variables {
    binary_authorization = { policy = "projects/acme-uat/platforms/cloudRun/policies/require-attestation" }
  }

  assert {
    condition     = google_cloud_run_v2_service.this[0].binary_authorization[0].policy == "projects/acme-uat/platforms/cloudRun/policies/require-attestation" && google_cloud_run_v2_service.this[0].binary_authorization[0].use_default == null
    error_message = "a named policy must replace use_default, never be set alongside it."
  }
}

run "binary_authorization_can_be_switched_off" {
  command = plan
  variables {
    binary_authorization = { enabled = false }
  }

  assert {
    condition     = length(google_cloud_run_v2_service.this[0].binary_authorization) == 0
    error_message = "binary_authorization.enabled = false must drop the block."
  }
}

run "rejects_malformed_binary_authorization_policy" {
  command = plan
  variables { binary_authorization = { policy = "require-attestation" } }
  expect_failures = [var.binary_authorization]
}

run "rejects_binary_authorization_policy_when_disabled" {
  command = plan
  variables { binary_authorization = { enabled = false, policy = "projects/acme-uat/platforms/cloudRun/policies/require-attestation" } }
  expect_failures = [var.binary_authorization]
}

run "pipeline_owns_the_image_by_default" {
  command = plan

  assert {
    condition     = length(google_cloud_run_v2_service.this) == 1 && length(google_cloud_run_v2_service.terraform_image) == 0
    error_message = "by default the service must stay at google_cloud_run_v2_service.this, which ignores the image (ADR-0019)."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].description == null
    error_message = "no description by default."
  }
  assert {
    condition     = google_cloud_run_v2_service.this[0].template[0].labels == google_cloud_run_v2_service.this[0].labels
    error_message = "revisions carry the service's labels by default."
  }
  assert {
    condition     = length(google_cloud_run_v2_service.this[0].template[0].containers[0].startup_probe[0].tcp_socket) == 0
    error_message = "the default startup probe is HTTP only."
  }
}

run "terraform_owns_the_image" {
  command = plan
  variables {
    image_owner = "terraform"
    invokers    = { scheduler = "serviceAccount:acme-uat-scheduler@acme-uat.iam.gserviceaccount.com" }
  }

  assert {
    condition     = length(google_cloud_run_v2_service.this) == 0 && length(google_cloud_run_v2_service.terraform_image) == 1
    error_message = "image_owner = terraform must use the block that does not ignore the image (ADR-0035)."
  }
  assert {
    condition     = google_cloud_run_v2_service.terraform_image[0].template[0].containers[0].image == var.image && google_cloud_run_v2_service.terraform_image[0].name == "acme-uat-orders-api"
    error_message = "the Terraform-owned service must have the same name and run var.image."
  }
  assert {
    condition     = google_cloud_run_v2_service_iam_member.invoker["scheduler"].name == "acme-uat-orders-api"
    error_message = "invokers must be granted on the Terraform-owned service too."
  }
  assert {
    condition     = output.name == "acme-uat-orders-api" && output.uri == "https://acme-uat-orders-api-abc123-ue.a.run.app"
    error_message = "outputs must describe the Terraform-owned service."
  }
}

run "disabled_creates_nothing_with_terraform_as_owner" {
  command = plan
  variables {
    enabled     = false
    image_owner = "terraform"
  }

  assert {
    condition     = length(google_cloud_run_v2_service.this) == 0 && length(google_cloud_run_v2_service.terraform_image) == 0 && output.uri == null
    error_message = "enabled = false must create nothing, whoever owns the image."
  }
}

# --- Adoption shapes: live services whose image Terraform deploys -----------------------------------

run "adopts_public_webhook_with_its_own_revision_labels" {
  command = plan
  variables {
    image_owner             = "terraform"
    name_override           = "scaler"
    description             = "Starts a worker per queued job."
    revision_labels         = { managed-by = "terraform", purpose = "scaler" }
    ingress                 = { public = { enabled = true, justification = "Webhook senders have no fixed address." } }
    unauthenticated         = { enabled = true, justification = "The service verifies each request's signature." }
    scaling                 = { max_instances = 1, concurrency = 10 }
    resources               = { startup_cpu_boost = false }
    execution_environment   = null
    request_timeout_seconds = 60
    probes = {
      path_deep = "/healthz"
      startup   = { period_seconds = 10, timeout_seconds = 1, failure_threshold = 3 }
      liveness  = { enabled = false }
    }
    binary_authorization = { enabled = false }
    deletion_protection  = { enabled = false }
  }

  assert {
    condition     = google_cloud_run_v2_service.terraform_image[0].description == "Starts a worker per queued job."
    error_message = "description must be passed through."
  }
  assert {
    condition     = google_cloud_run_v2_service.terraform_image[0].template[0].labels == tomap({ managed-by = "terraform", purpose = "scaler" })
    error_message = "revision_labels must replace the revision's labels exactly."
  }
  assert {
    condition     = google_cloud_run_v2_service.terraform_image[0].labels["module"] == "gcp-cloud-run-service" && google_cloud_run_v2_service.terraform_image[0].labels["tenant"] == "acme"
    error_message = "the service keeps the standard labels whatever revision_labels says (MS-3.4)."
  }
  assert {
    condition     = google_cloud_run_v2_service.terraform_image[0].template[0].containers[0].startup_probe[0].http_get[0].path == "/healthz" && google_cloud_run_v2_service.terraform_image[0].template[0].containers[0].startup_probe[0].timeout_seconds == 1
    error_message = "the live HTTP probe must be expressible."
  }
  assert {
    condition     = google_cloud_run_v2_service.terraform_image[0].ingress == "INGRESS_TRAFFIC_ALL" && google_cloud_run_v2_service.terraform_image[0].invoker_iam_disabled == true && length(google_cloud_run_v2_service.terraform_image[0].binary_authorization) == 0 && google_cloud_run_v2_service.terraform_image[0].deletion_protection == false
    error_message = "ingress, invoker check, Binary Authorization and deletion protection must stay as they are live."
  }
}

run "adopts_internal_service_that_never_set_a_probe" {
  command = plan
  variables {
    image_owner             = "terraform"
    name_override           = "calculator"
    revision_labels         = {}
    port                    = 8000
    ingress                 = { internal_only = true }
    unauthenticated         = { enabled = true, justification = "Every call carries the service's own token." }
    scaling                 = { max_instances = 2 }
    resources               = { startup_cpu_boost = false }
    execution_environment   = null
    request_timeout_seconds = 300
    probes                  = { startup = { type = "none" }, liveness = { enabled = false } }
    secret_env              = { SERVICE_TOKENS = { secret = "acme-uat-calculator-token" } }
    binary_authorization    = { enabled = false }
  }

  assert {
    condition     = length(google_cloud_run_v2_service.terraform_image[0].template[0].containers[0].startup_probe) == 0 && length(google_cloud_run_v2_service.terraform_image[0].template[0].containers[0].liveness_probe) == 0
    error_message = "startup.type = none must set no startup probe."
  }
  assert {
    condition     = google_cloud_run_v2_service.terraform_image[0].template[0].labels == null
    error_message = "revision_labels = {} must leave the revision without labels."
  }
  assert {
    condition     = google_cloud_run_v2_service.terraform_image[0].template[0].timeout == "300s" && google_cloud_run_v2_service.terraform_image[0].template[0].max_instance_request_concurrency == 80 && google_cloud_run_v2_service.terraform_image[0].template[0].containers[0].resources[0].startup_cpu_boost == false && length(google_cloud_run_v2_service.terraform_image[0].template[0].vpc_access) == 0
    error_message = "timeout, concurrency, CPU boost and egress must stay as they are live."
  }
}

run "adopts_internal_service_with_a_tcp_probe" {
  command = plan
  variables {
    image_owner             = "terraform"
    revision_labels         = {}
    port                    = 8000
    ingress                 = { internal_only = true }
    vpc_access              = { network = "projects/acme-uat/global/networks/main", subnetwork = "projects/acme-uat/regions/us-east1/subnetworks/run", egress = "ALL_TRAFFIC" }
    request_timeout_seconds = 420
    probes = {
      startup  = { type = "tcp", period_seconds = 5, timeout_seconds = 5, failure_threshold = 36 }
      liveness = { enabled = false }
    }
  }

  assert {
    condition     = google_cloud_run_v2_service.terraform_image[0].template[0].containers[0].startup_probe[0].tcp_socket[0].port == 8000 && length(google_cloud_run_v2_service.terraform_image[0].template[0].containers[0].startup_probe[0].http_get) == 0
    error_message = "startup.type = tcp must check the port and nothing else."
  }
  assert {
    condition     = google_cloud_run_v2_service.terraform_image[0].template[0].containers[0].startup_probe[0].period_seconds == 5 && google_cloud_run_v2_service.terraform_image[0].template[0].containers[0].startup_probe[0].timeout_seconds == 5 && google_cloud_run_v2_service.terraform_image[0].template[0].containers[0].startup_probe[0].failure_threshold == 36
    error_message = "a TCP probe keeps its timings."
  }
}

run "adopts_single_request_runner_on_gen1" {
  command = plan
  variables {
    image_owner             = "terraform"
    revision_labels         = {}
    command                 = ["python"]
    args                    = ["/opt/server.py"]
    ingress                 = { internal_only = true }
    execution_environment   = "EXECUTION_ENVIRONMENT_GEN1"
    scaling                 = { max_instances = 8, concurrency = 1 }
    resources               = { memory = "2Gi" }
    request_timeout_seconds = 360
    probes                  = { startup = { type = "none" }, liveness = { enabled = false } }
    invokers                = { caller = "serviceAccount:acme-uat-caller@acme-uat.iam.gserviceaccount.com" }
  }

  assert {
    condition     = google_cloud_run_v2_service.terraform_image[0].template[0].execution_environment == "EXECUTION_ENVIRONMENT_GEN1" && google_cloud_run_v2_service.terraform_image[0].template[0].max_instance_request_concurrency == 1 && google_cloud_run_v2_service.terraform_image[0].template[0].scaling[0].max_instance_count == 8
    error_message = "gen1 and one request per instance must be expressible."
  }
  assert {
    condition     = google_cloud_run_v2_service.terraform_image[0].invoker_iam_disabled == false && length(google_cloud_run_v2_service_iam_member.invoker) == 1
    error_message = "the invoker check stays on, with one caller."
  }
}

run "adopts_gateway_with_a_mounted_config" {
  command = plan
  variables {
    image_owner             = "terraform"
    revision_labels         = {}
    port                    = 4000
    args                    = ["--port", "4000", "--config", "/etc/gateway/config.yaml"]
    ingress                 = { internal_only = true }
    unauthenticated         = { enabled = true, justification = "The gateway checks its own key on every request." }
    scaling                 = { min_instances = 1, max_instances = 2 }
    execution_environment   = null
    request_timeout_seconds = 900
    probes                  = { startup = { type = "none" }, liveness = { enabled = false } }
    secret_files            = { config = { secret = "acme-uat-gateway-config", directory = "/etc/gateway", file = "config.yaml" } }
  }

  assert {
    condition     = google_cloud_run_v2_service.terraform_image[0].template[0].volumes[0].secret[0].secret == "acme-uat-gateway-config" && google_cloud_run_v2_service.terraform_image[0].template[0].containers[0].volume_mounts[0].mount_path == "/etc/gateway" && google_cloud_run_v2_service.terraform_image[0].template[0].containers[0].command == null
    error_message = "the config volume and arguments must be expressible without an entrypoint."
  }
  assert {
    condition     = google_cloud_run_v2_service.terraform_image[0].template[0].scaling[0].min_instance_count == 1 && google_cloud_run_v2_service.terraform_image[0].template[0].execution_environment == null
    error_message = "a warm instance and an unset execution environment must be expressible."
  }
}

run "adopts_streaming_server" {
  command = plan
  variables {
    image_owner             = "terraform"
    revision_labels         = {}
    port                    = 8000
    ingress                 = { public = { enabled = true, justification = "Browsers call the server directly." } }
    unauthenticated         = { enabled = true, justification = "The server verifies the caller's sign-in token itself." }
    session_affinity        = true
    scaling                 = { max_instances = 1 }
    resources               = { memory = "1Gi", cpu_idle = false }
    request_timeout_seconds = 3600
    probes                  = { startup = { type = "none" }, liveness = { enabled = false } }
  }

  assert {
    condition     = google_cloud_run_v2_service.terraform_image[0].template[0].session_affinity == true && google_cloud_run_v2_service.terraform_image[0].template[0].timeout == "3600s" && google_cloud_run_v2_service.terraform_image[0].template[0].containers[0].resources[0].cpu_idle == false && google_cloud_run_v2_service.terraform_image[0].template[0].containers[0].resources[0].startup_cpu_boost == true
    error_message = "affinity, an hour's timeout and always-allocated CPU must be expressible."
  }
}

run "rejects_unknown_image_owner" {
  command = plan
  variables { image_owner = "both" }
  expect_failures = [var.image_owner]
}

run "rejects_unknown_startup_probe_type" {
  command = plan
  variables { probes = { startup = { type = "grpc" } } }
  expect_failures = [var.probes]
}

run "rejects_long_description" {
  command = plan
  variables { description = join("", [for i in range(513) : "x"]) }
  expect_failures = [var.description]
}

run "rejects_invalid_revision_label" {
  command = plan
  variables { revision_labels = { Purpose = "scaler" } }
  expect_failures = [var.revision_labels]
}

run "rejects_unauthenticated_behind_internal_ingress_with_terraform_as_owner" {
  command = plan
  variables {
    image_owner     = "terraform"
    unauthenticated = { enabled = true, justification = "The service verifies each request's signature." }
  }
  expect_failures = [google_cloud_run_v2_service.terraform_image[0]]
}

run "rejects_service_name_too_long_with_terraform_as_owner" {
  command = plan
  variables {
    image_owner = "terraform"
    name        = "a-service-name-that-is-much-much-too-long"
  }
  expect_failures = [google_cloud_run_v2_service.terraform_image[0]]
}

run "rejects_public_ingress_without_justification" {
  command = plan
  variables { ingress = { public = { enabled = true } } }
  expect_failures = [var.ingress]
}

run "rejects_unauthenticated_without_justification" {
  command = plan
  variables { unauthenticated = { enabled = true, justification = "webhook" } }
  expect_failures = [var.unauthenticated]
}

run "rejects_unauthenticated_behind_internal_ingress" {
  command = plan
  variables { unauthenticated = { enabled = true, justification = "GitHub cannot send an identity token; the service verifies signatures." } }
  expect_failures = [google_cloud_run_v2_service.this[0]]
}

run "rejects_public_and_internal_only" {
  command = plan
  variables { ingress = { internal_only = true, public = { enabled = true, justification = "GitHub webhooks reach the service from the internet." } } }
  expect_failures = [var.ingress]
}

run "rejects_sandboxes_on_gen1" {
  command = plan
  variables {
    execution_environment = "EXECUTION_ENVIRONMENT_GEN1"
    sandboxes             = { enabled = true }
  }
  expect_failures = [var.sandboxes]
}

run "rejects_invalid_secret_file_version" {
  command = plan
  variables { secret_files = { a = { secret = "s", version = "newest", directory = "/etc/a", file = "a" } } }
  expect_failures = [var.secret_files]
}

run "rejects_secret_file_at_root" {
  command = plan
  variables { secret_files = { a = { secret = "s", directory = "/", file = "a" } } }
  expect_failures = [var.secret_files]
}

run "rejects_two_secret_files_in_one_directory" {
  command = plan
  variables { secret_files = { a = { secret = "s", directory = "/etc/a", file = "a" }, b = { secret = "s", directory = "/etc/a", file = "a" } } }
  expect_failures = [var.secret_files]
}

run "rejects_all_users_invoker" {
  command = plan
  variables { invokers = { everyone = "allUsers" } }
  expect_failures = [var.invokers]
}

run "rejects_image_without_tag_or_digest" {
  command = plan
  variables { image = "orders" }
  expect_failures = [var.image]
}

run "rejects_default_compute_service_account" {
  command = plan
  variables { service_account = "123456789-compute@developer.gserviceaccount.com" }
  expect_failures = [var.service_account]
}

run "rejects_invalid_resources" {
  command = plan
  variables { resources = { cpu = "3" } }
  expect_failures = [var.resources]
}

run "rejects_min_above_max" {
  command = plan
  variables { scaling = { min_instances = 5, max_instances = 2 } }
  expect_failures = [var.scaling]
}

run "rejects_port_env" {
  command = plan
  variables { env = { PORT = "9000" } }
  expect_failures = [var.env]
}

run "rejects_invalid_secret_version" {
  command = plan
  variables { secret_env = { DATABASE_URL = { secret = "dsn", version = "newest" } } }
  expect_failures = [var.secret_env]
}

run "rejects_relative_probe_path" {
  command = plan
  variables { probes = { path = "health" } }
  expect_failures = [var.probes]
}

run "rejects_invalid_vpc_egress" {
  command = plan
  variables { vpc_access = { network = "n", subnetwork = "s", egress = "SOME" } }
  expect_failures = [var.vpc_access]
}

run "rejects_invalid_timeout" {
  command = plan
  variables { request_timeout_seconds = 0 }
  expect_failures = [var.request_timeout_seconds]
}

run "rejects_invalid_port" {
  command = plan
  variables { port = 70000 }
  expect_failures = [var.port]
}

run "rejects_invalid_region" {
  command = plan
  variables { region = "us" }
  expect_failures = [var.region]
}

run "rejects_invalid_project_id" {
  command = plan
  variables { project_id = "Bad_Project" }
  expect_failures = [var.project_id]
}

run "rejects_invalid_kms_key" {
  command = plan
  variables { encryption = { kms_key_name = "run-key" } }
  expect_failures = [var.encryption]
}

run "rejects_service_name_too_long" {
  command = plan
  variables { name = "a-service-name-that-is-much-much-too-long" }
  expect_failures = [google_cloud_run_v2_service.this[0]]
}
