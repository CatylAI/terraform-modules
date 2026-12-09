# Every input group exercised. In a root, these values live in envs/<env>.tfvars, not here.
module "tasks" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
    labels      = { team = "platform" }
  }
  name          = "tasks"
  name_override = null
  project_id    = "acme-uat"

  publishers = { webhook = "serviceAccount:acme-uat-orders-webhook@acme-uat.iam.gserviceaccount.com" }

  subscriptions = {
    # A work queue: long ack deadline for slow tasks, five tries, then the dead-letter topic.
    workers = {
      ack_deadline_seconds    = 600
      message_retention_days  = 7
      max_delivery_attempts   = 5
      minimum_backoff_seconds = 10
      maximum_backoff_seconds = 600
      subscribers = {
        worker = "serviceAccount:acme-uat-orders-worker@acme-uat.iam.gserviceaccount.com"
        scaler = "serviceAccount:acme-uat-orders-keda@acme-uat.iam.gserviceaccount.com"
      }
    }
    # An audit copy that keeps acknowledged messages for replay, and expires if abandoned.
    audit = {
      message_retention_days       = 31
      retain_acked_messages        = true
      expire_after_idle_days       = 90
      enable_message_ordering      = false
      enable_exactly_once_delivery = false
      filter                       = "attributes.kind = \"task\""
    }
  }

  dead_letter = { enabled = true, retention_days = 14 }

  # Residency: messages are stored only in these regions, on both topics.
  message_storage_policy = { allowed_persistence_regions = ["us-east1", "us-central1"], enforce_in_transit = false }
  encryption             = { kms_key_name = "projects/acme-kms/locations/us-east1/keyRings/pubsub/cryptoKeys/orders" }

  deletion_protection = { enabled = true }
}
