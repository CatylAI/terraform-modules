# Every input group exercised: a nightly document import, split over four tasks. In a root, these
# values live in envs/<env>.tfvars, not here.
module "ingest" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "search"
    repo        = "orders-service"
    labels      = { team = "platform" }
  }
  name            = "ingest"
  name_override   = null
  project_id      = "acme-prod"
  region          = "us-east1"
  image           = "us-east1-docker.pkg.dev/acme-prod/apps/ingest@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  service_account = "acme-prod-search-ingest@acme-prod.iam.gserviceaccount.com"

  command = ["python3"]
  args    = ["-m", "ingest", "--config", "/etc/ingest/config.yaml"]

  env        = { SOURCE_BUCKET = "acme-prod-search-documents" }
  secret_env = { DATABASE_URL = { secret = "acme-prod-search-db-dsn", version = "latest" } }
  secret_files = {
    config = { secret = "acme-prod-search-ingest-config", version = "latest", directory = "/etc/ingest", file = "config.yaml" }
  }

  resources = { cpu = "2", memory = "2Gi" }
  tasks     = { count = 4, parallelism = 2, max_retries = 2, timeout_seconds = 3600 }

  schedule = {
    cron            = "0 3 * * *"
    time_zone       = "America/New_York"
    service_account = "acme-prod-search-scheduler@acme-prod.iam.gserviceaccount.com"
    paused          = false
    retry_count     = 3
  }
  invokers = { deploy = "serviceAccount:acme-prod-search-deploy@acme-prod.iam.gserviceaccount.com" }

  vpc_access = {
    network    = "projects/acme-prod/global/networks/acme-prod-search-main"
    subnetwork = "projects/acme-prod/regions/us-east1/subnetworks/acme-prod-search-main-run"
    egress     = "PRIVATE_RANGES_ONLY"
  }

  encryption           = { kms_key_name = "projects/acme-prod/locations/us-east1/keyRings/run/cryptoKeys/ingest" }
  binary_authorization = { enabled = true }
  deletion_protection  = { enabled = true }
}

# A migration that a bot's image commit rolls out: terraform apply updates the job, runs it, and
# stops there if it fails (ADR-0035).
module "migrate" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "search"
    repo        = "orders-service"
  }
  name             = "migrate"
  project_id       = "acme-prod"
  region           = "us-east1"
  image            = "us-east1-docker.pkg.dev/acme-prod/apps/migrate:1.4.2"
  image_owner      = "terraform"
  service_account  = "acme-prod-search-migrate@acme-prod.iam.gserviceaccount.com"
  execution_labels = { team = "platform" }

  run_on_apply = { trigger = substr(sha256("1.4.2"), 0, 8), wait_minutes = 30 }
  tasks        = { max_retries = 0 }
}
