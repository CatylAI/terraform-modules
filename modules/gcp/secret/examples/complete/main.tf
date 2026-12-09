# Every input group exercised. In a root, these values live in envs/<env>.tfvars, not here.
module "secret" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
    labels      = { team = "platform" }
  }
  name          = "db-dsn"
  name_override = null
  project_id    = "acme-uat"

  # Pin the payload to two regions, each encrypted with a key in that region.
  replication = {
    locations = {
      us-east1 = { kms_key_name = "projects/acme-kms/locations/us-east1/keyRings/secrets/cryptoKeys/orders" }
      us-west1 = { kms_key_name = "projects/acme-kms/locations/us-west1/keyRings/secrets/cryptoKeys/orders" }
    }
  }
  # Applies to automatic replication only, so it stays unset here.
  encryption = {}

  version_destroy_ttl = "604800s" # a week to restore a version destroyed by mistake

  # A reminder every 30 days to the topic the rotator listens on. The Secret Manager service agent
  # needs roles/pubsub.publisher on the topic, granted in the root.
  rotation = {
    enabled            = true
    period             = "2592000s"
    next_rotation_time = "2027-01-01T00:00:00Z"
    topic_id           = "projects/acme-uat/topics/secret-rotation"
  }

  access = {
    runtime = {
      role    = "roles/secretmanager.secretAccessor"
      members = { api = "serviceAccount:acme-uat-orders-api@acme-uat.iam.gserviceaccount.com" }
    }
    rotation = {
      role    = "roles/secretmanager.secretVersionAdder"
      members = { rotator = "serviceAccount:acme-uat-orders-rotator@acme-uat.iam.gserviceaccount.com" }
    }
  }

  deletion_protection = { enabled = true }
}
