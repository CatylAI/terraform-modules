# Every input group exercised. In a root, these values live in envs/<env>.tfvars, not here.
module "images" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
    labels      = { team = "platform" }
  }
  name          = "images"
  name_override = null
  project_id    = "acme-uat"
  location      = "us-east1"
  description   = "Orders service container images."

  immutable_tags = true

  cleanup = {
    enabled                  = true
    dry_run                  = false
    untagged_older_than_days = 3
    delete_old_tagged        = true
    tagged_older_than_days   = 90
    keep_most_recent         = 20
  }

  encryption = { kms_key_name = "projects/acme-kms/locations/us-east1/keyRings/images/cryptoKeys/orders" }

  # Scanning runs once the project enables containerscanning.googleapis.com.
  vulnerability_scanning = { enabled = true }

  access = {
    # CI pushes; nothing else can.
    ci = {
      role    = "roles/artifactregistry.writer"
      members = { github-actions = "serviceAccount:acme-uat-orders-ci@acme-uat.iam.gserviceaccount.com" }
    }
    runtime = {
      role    = "roles/artifactregistry.reader"
      members = { gke-nodes = "serviceAccount:acme-uat-orders-nodes@acme-uat.iam.gserviceaccount.com" }
    }
  }

  deletion_protection = { enabled = true }
}

# A pull-through cache of Docker Hub, read with a token held in Secret Manager.
module "docker_hub" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "docker-hub"
  project_id = "acme-uat"
  location   = "us-east1"

  remote = {
    enabled = true
    preset  = "docker-hub"
    credentials = {
      username                = "acme-bot"
      password_secret_version = "projects/acme-uat/secrets/docker-hub-token/versions/1"
    }
  }

  access = {
    runtime = {
      role    = "roles/artifactregistry.reader"
      members = { gke-nodes = "serviceAccount:acme-uat-orders-nodes@acme-uat.iam.gserviceaccount.com" }
    }
  }
}
