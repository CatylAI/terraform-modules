# Every input group exercised: a public webhook receiver. In a root, these values live in
# envs/<env>.tfvars, not here.
module "webhook" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "agent"
    repo        = "orders-service"
    labels      = { team = "platform" }
  }
  name            = "webhook"
  name_override   = null
  project_id      = "acme-prod"
  region          = "us-east1"
  image           = "us-east1-docker.pkg.dev/acme-prod/apps/webhook@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  service_account = "acme-prod-agent-webhook@acme-prod.iam.gserviceaccount.com"
  port            = 8080

  resources = { cpu = "1", memory = "512Mi", cpu_idle = true, startup_cpu_boost = true }
  scaling   = { min_instances = 0, max_instances = 20, concurrency = 80 }
  probes    = { path = "/health", path_deep = "/health?deep=true" }

  env        = { TOPIC = "projects/acme-prod/topics/acme-prod-agent-events" }
  secret_env = { WEBHOOK_SECRET = { secret = "acme-prod-agent-webhook-secret", version = "latest" } }

  # GitHub delivers webhooks from the internet without an identity token.
  ingress         = { public = { enabled = true, justification = "GitHub webhooks reach the service from the internet." } }
  unauthenticated = { enabled = true, justification = "GitHub cannot send an identity token; the service verifies each HMAC signature." }
  invokers        = { monitor = "serviceAccount:acme-prod-uptime@acme-prod.iam.gserviceaccount.com" }

  vpc_access = {
    network    = "projects/acme-prod/global/networks/acme-prod-agent-main"
    subnetwork = "projects/acme-prod/regions/us-east1/subnetworks/acme-prod-agent-main-run"
    egress     = "PRIVATE_RANGES_ONLY"
  }

  # Enforce the project's default Binary Authorization policy, managed in the project's root.
  binary_authorization = { enabled = true }

  request_timeout_seconds = 30
  encryption              = { kms_key_name = "projects/acme-prod/locations/us-east1/keyRings/run/cryptoKeys/webhook" }
  deletion_protection     = { enabled = true }
}

# An internal gateway that checks its own keys: reachable only from the VPC, with a mounted config
# file, custom arguments and sandboxes for running untrusted code.
module "gateway" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "agent"
    repo        = "orders-service"
  }
  name            = "gateway"
  project_id      = "acme-prod"
  region          = "us-east1"
  image           = "us-east1-docker.pkg.dev/acme-prod/apps/gateway@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  service_account = "acme-prod-agent-gateway@acme-prod.iam.gserviceaccount.com"
  description     = "Routes model calls and checks each caller's virtual key."

  # A bot commits each new digest above, and terraform apply deploys it (ADR-0035).
  image_owner     = "terraform"
  revision_labels = { team = "platform" }
  probes          = { startup = { type = "tcp", period_seconds = 10, timeout_seconds = 5 } }

  command = ["gateway"]
  args    = ["--config", "/etc/gateway/config.yaml"]
  secret_files = {
    config = { secret = "acme-prod-agent-gateway-config", directory = "/etc/gateway", file = "config.yaml" }
  }

  ingress          = { internal_only = true }
  unauthenticated  = { enabled = true, justification = "The gateway checks its own virtual key on every request." }
  session_affinity = true
  sandboxes        = { enabled = true }
  resources        = { cpu = "2", memory = "4Gi" }
  scaling          = { max_instances = 4, concurrency = 8 }
}
