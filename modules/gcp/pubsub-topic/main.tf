module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "gcp-pubsub-topic"
  name_override = var.name_override
}

locals {
  day             = 86400
  deletion_policy = var.deletion_protection.enabled ? "PREVENT" : "DELETE"
  subscriptions   = var.enabled ? var.subscriptions : {}
  dead_letter_on  = var.enabled && var.dead_letter.enabled && length(var.subscriptions) > 0
  dead_letter     = coalesce(var.dead_letter.name_override, "${module.context.name}-dead-letter")

  # Pub/Sub moves undeliverable messages as its project-level service agent, which needs publish
  # on the dead-letter topic and subscribe on each source subscription.
  service_agent = local.dead_letter_on ? "serviceAccount:service-${data.google_project.this[0].number}@gcp-sa-pubsub.iam.gserviceaccount.com" : null

  publishers = var.enabled ? var.publishers : {}

  # Keyed by the caller's member name, never the member string: a principal created in the same
  # apply is unknown at plan time (MS-2.6). tests/same_apply.tftest.hcl holds this.
  subscribers = { for pair in flatten([
    for key, sub in local.subscriptions : [
      for member_key, member in sub.subscribers : { key = "${key}/${member_key}", subscription = key, member = member }
    ]
  ]) : pair.key => { subscription = pair.subscription, member = pair.member } }
}

data "google_project" "this" {
  count = local.dead_letter_on ? 1 : 0

  project_id = var.project_id
}

resource "google_pubsub_topic" "this" {
  count = var.enabled ? 1 : 0

  project         = var.project_id
  name            = module.context.name
  labels          = module.context.labels
  kms_key_name    = var.encryption.kms_key_name
  deletion_policy = local.deletion_policy

  message_retention_duration = var.message_retention_days == null ? null : "${var.message_retention_days * local.day}s"

  dynamic "message_storage_policy" {
    for_each = var.message_storage_policy == null ? [] : [var.message_storage_policy]
    content {
      allowed_persistence_regions = message_storage_policy.value.allowed_persistence_regions
      enforce_in_transit          = message_storage_policy.value.enforce_in_transit
    }
  }

  lifecycle {
    precondition {
      condition     = can(regex("^[A-Za-z][A-Za-z0-9._~+%-]{2,222}$", module.context.name)) && !startswith(lower(module.context.name), "goog")
      error_message = "The topic name must be 3-223 characters of letters, digits and . _ ~ + % -, start with a letter and not start with \"goog\". Subscription names add up to 32 characters to it. When adopting an existing topic, set name_override to its name (ADR-0013)."
    }
  }
}

resource "google_pubsub_subscription" "this" {
  for_each = local.subscriptions

  project                      = var.project_id
  name                         = "${module.context.name}-${each.key}"
  topic                        = google_pubsub_topic.this[0].id
  labels                       = module.context.labels
  ack_deadline_seconds         = each.value.ack_deadline_seconds
  message_retention_duration   = "${each.value.message_retention_days * local.day}s"
  retain_acked_messages        = each.value.retain_acked_messages
  enable_message_ordering      = each.value.enable_message_ordering
  enable_exactly_once_delivery = each.value.enable_exactly_once_delivery
  filter                       = each.value.filter
  deletion_policy              = local.deletion_policy

  # An empty ttl means the subscription never expires, so a quiet week cannot delete the queue.
  expiration_policy {
    ttl = each.value.expire_after_idle_days == null ? "" : "${each.value.expire_after_idle_days * local.day}s"
  }

  retry_policy {
    minimum_backoff = "${each.value.minimum_backoff_seconds}s"
    maximum_backoff = "${each.value.maximum_backoff_seconds}s"
  }

  dynamic "dead_letter_policy" {
    for_each = local.dead_letter_on ? [each.value.max_delivery_attempts] : []
    content {
      dead_letter_topic     = google_pubsub_topic.dead_letter[0].id
      max_delivery_attempts = dead_letter_policy.value
    }
  }

  # Push always authenticates: Pub/Sub signs each request with an OIDC token for the given
  # service account, which the endpoint verifies (MS-5).
  dynamic "push_config" {
    for_each = each.value.push == null ? [] : [each.value.push]
    content {
      push_endpoint = push_config.value.endpoint
      oidc_token {
        service_account_email = push_config.value.service_account_email
        audience              = push_config.value.audience
      }
    }
  }
}

# A topic with no subscription drops what is published to it, so the dead-letter topic always
# carries a subscription that keeps undeliverable messages for inspection and replay.
resource "google_pubsub_topic" "dead_letter" {
  count = local.dead_letter_on ? 1 : 0

  project         = var.project_id
  name            = local.dead_letter
  labels          = module.context.labels
  kms_key_name    = var.encryption.kms_key_name
  deletion_policy = local.deletion_policy

  message_retention_duration = var.dead_letter.topic_retention_days == null ? null : "${var.dead_letter.topic_retention_days * local.day}s"

  dynamic "message_storage_policy" {
    for_each = var.message_storage_policy == null ? [] : [var.message_storage_policy]
    content {
      allowed_persistence_regions = message_storage_policy.value.allowed_persistence_regions
      enforce_in_transit          = message_storage_policy.value.enforce_in_transit
    }
  }
}

resource "google_pubsub_subscription" "dead_letter" {
  count = local.dead_letter_on ? 1 : 0

  project                    = var.project_id
  name                       = local.dead_letter
  topic                      = google_pubsub_topic.dead_letter[0].id
  labels                     = module.context.labels
  message_retention_duration = "${var.dead_letter.retention_days * local.day}s"
  deletion_policy            = local.deletion_policy

  expiration_policy {
    ttl = ""
  }
}

resource "google_pubsub_topic_iam_member" "dead_letter_service_agent" {
  count = local.dead_letter_on ? 1 : 0

  project = var.project_id
  topic   = google_pubsub_topic.dead_letter[0].name
  role    = "roles/pubsub.publisher"
  member  = local.service_agent
}

# Subscription grants name the subscription by its full id (projects/<p>/subscriptions/<s>) and set
# no project: the provider stores subscription verbatim and replaces the grant when the form
# changes, so this matches grants adopted from callers that used the id.
resource "google_pubsub_subscription_iam_member" "dead_letter_service_agent" {
  for_each = local.dead_letter_on ? local.subscriptions : {}

  subscription = google_pubsub_subscription.this[each.key].id
  role         = "roles/pubsub.subscriber"
  member       = local.service_agent
}

# Every binding below is a single IAM member, so the module adds grants and never takes over (or
# removes) a binding it did not create.
resource "google_pubsub_topic_iam_member" "publishers" {
  for_each = local.publishers

  project = var.project_id
  topic   = google_pubsub_topic.this[0].name
  role    = "roles/pubsub.publisher"
  member  = each.value
}

resource "google_pubsub_subscription_iam_member" "subscribers" {
  for_each = local.subscribers

  subscription = google_pubsub_subscription.this[each.value.subscription].id
  role         = "roles/pubsub.subscriber"
  member       = each.value.member
}
