# The outputs and the service agent are read at plan time, so computed values get realistic values
# during plan rather than the mock's random strings (or unknowns).
mock_provider "google" {
  mock_data "google_project" {
    defaults = {
      number = "123456789012"
    }
  }
  mock_resource "google_pubsub_topic" {
    override_during = plan
    defaults = {
      id = "projects/acme-uat/topics/acme-uat-orders-tasks"
    }
  }
  mock_resource "google_pubsub_subscription" {
    override_during = plan
    defaults = {
      id = "projects/acme-uat/subscriptions/acme-uat-orders-tasks-workers"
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
  name       = "tasks"
  project_id = "acme-uat"
}

run "topic_only_by_default" {
  command = plan

  assert {
    condition     = google_pubsub_topic.this[0].name == "acme-uat-orders-tasks" && google_pubsub_topic.this[0].project == "acme-uat"
    error_message = "topic name must follow <tenant>-<environment>-<component>-<name>, in project_id."
  }
  assert {
    condition     = google_pubsub_topic.this[0].deletion_policy == "PREVENT"
    error_message = "the topic must be deletion-protected by default."
  }
  assert {
    condition     = google_pubsub_topic.this[0].kms_key_name == null
    error_message = "Google-managed encryption by default."
  }
  assert {
    condition     = length(google_pubsub_subscription.this) == 0 && length(google_pubsub_topic.dead_letter) == 0 && length(google_pubsub_subscription.dead_letter) == 0
    error_message = "no subscriptions, and so no dead-letter topic, by default."
  }
  assert {
    condition     = length(google_pubsub_topic_iam_member.publishers) == 0 && length(google_pubsub_subscription_iam_member.subscribers) == 0
    error_message = "nobody may publish or subscribe by default."
  }
  assert {
    condition     = length(data.google_project.this) == 0
    error_message = "the project is not read when no dead-letter topic exists."
  }
  assert {
    condition     = length(google_pubsub_topic.this[0].message_storage_policy) == 0
    error_message = "no message storage policy by default: residency is an explicit choice."
  }
}

run "subscription_secure_defaults" {
  command = plan
  variables {
    subscriptions = { workers = {} }
  }

  assert {
    condition     = google_pubsub_subscription.this["workers"].name == "acme-uat-orders-tasks-workers" && google_pubsub_subscription.this["workers"].topic == "projects/acme-uat/topics/acme-uat-orders-tasks"
    error_message = "a subscription is named <topic>-<key> and attached to the topic."
  }
  assert {
    condition     = google_pubsub_subscription.this["workers"].message_retention_duration == "604800s" && google_pubsub_subscription.this["workers"].retain_acked_messages == false
    error_message = "unacknowledged messages are kept 7 days and acknowledged ones are not kept, by default (MS-14.3)."
  }
  assert {
    condition     = google_pubsub_subscription.this["workers"].expiration_policy[0].ttl == ""
    error_message = "an idle subscription must never expire by default."
  }
  assert {
    condition     = google_pubsub_subscription.this["workers"].ack_deadline_seconds == 60
    error_message = "the ack deadline defaults to 60 seconds."
  }
  assert {
    condition     = google_pubsub_subscription.this["workers"].retry_policy[0].minimum_backoff == "10s" && google_pubsub_subscription.this["workers"].retry_policy[0].maximum_backoff == "600s"
    error_message = "redelivery backs off from 10 to 600 seconds by default."
  }
  assert {
    condition     = google_pubsub_subscription.this["workers"].deletion_policy == "PREVENT"
    error_message = "subscriptions must be deletion-protected by default."
  }
  assert {
    condition     = google_pubsub_subscription.this["workers"].enable_exactly_once_delivery == false && google_pubsub_subscription.this["workers"].enable_message_ordering == false
    error_message = "exactly-once delivery and ordering are off by default."
  }
}

run "dead_letter_by_default" {
  command = plan
  variables {
    subscriptions = { workers = {} }
  }

  assert {
    condition     = google_pubsub_topic.dead_letter[0].name == "acme-uat-orders-tasks-dead-letter" && google_pubsub_topic.dead_letter[0].deletion_policy == "PREVENT"
    error_message = "a deletion-protected dead-letter topic named <topic>-dead-letter must exist."
  }
  assert {
    condition     = google_pubsub_subscription.this["workers"].dead_letter_policy[0].max_delivery_attempts == 5 && google_pubsub_subscription.this["workers"].dead_letter_policy[0].dead_letter_topic == google_pubsub_topic.dead_letter[0].id
    error_message = "each subscription dead-letters after 5 delivery attempts."
  }
  assert {
    condition     = google_pubsub_subscription.dead_letter[0].message_retention_duration == "604800s" && google_pubsub_subscription.dead_letter[0].expiration_policy[0].ttl == ""
    error_message = "the dead-letter subscription keeps messages 7 days and never expires."
  }
  assert {
    condition     = google_pubsub_topic_iam_member.dead_letter_service_agent[0].member == "serviceAccount:service-123456789012@gcp-sa-pubsub.iam.gserviceaccount.com" && google_pubsub_topic_iam_member.dead_letter_service_agent[0].role == "roles/pubsub.publisher"
    error_message = "the Pub/Sub service agent must be able to publish to the dead-letter topic."
  }
  assert {
    condition     = google_pubsub_subscription_iam_member.dead_letter_service_agent["workers"].role == "roles/pubsub.subscriber" && google_pubsub_subscription_iam_member.dead_letter_service_agent["workers"].subscription == "projects/acme-uat/subscriptions/acme-uat-orders-tasks-workers"
    error_message = "the Pub/Sub service agent must be able to subscribe to each source subscription."
  }
}

run "naming_and_labels" {
  command = plan
  variables {
    context       = { tenant = "acme", environment = "uat", component = "orders", repo = "orders-service", labels = { team = "platform" } }
    subscriptions = { workers = {} }
  }

  assert {
    condition     = google_pubsub_topic.this[0].labels["managed-by"] == "terraform" && google_pubsub_topic.this[0].labels["module"] == "gcp-pubsub-topic" && google_pubsub_topic.this[0].labels["team"] == "platform"
    error_message = "reserved and caller labels must be applied to the topic (MS-3.4)."
  }
  assert {
    condition     = google_pubsub_subscription.this["workers"].labels["environment"] == "uat" && google_pubsub_topic.dead_letter[0].labels["component"] == "orders" && google_pubsub_subscription.dead_letter[0].labels["module"] == "gcp-pubsub-topic"
    error_message = "labels must be applied to subscriptions and the dead-letter resources too."
  }
}

run "outputs" {
  command = plan
  variables {
    subscriptions = { workers = {} }
  }

  assert {
    condition     = output.topic_id == "projects/acme-uat/topics/acme-uat-orders-tasks" && output.topic_name == "acme-uat-orders-tasks"
    error_message = "topic outputs must be the topic's id and name."
  }
  assert {
    condition     = output.subscription_names == { workers = "acme-uat-orders-tasks-workers" } && keys(output.subscription_ids) == ["workers"]
    error_message = "subscription outputs must be keyed like var.subscriptions."
  }
  assert {
    condition     = output.dead_letter_topic_id != null && output.dead_letter_subscription_id != null
    error_message = "dead-letter outputs must be set when dead lettering is on."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables {
    enabled       = false
    subscriptions = { workers = { subscribers = { worker = "serviceAccount:worker@acme-uat.iam.gserviceaccount.com" } } }
    publishers    = { api = "serviceAccount:api@acme-uat.iam.gserviceaccount.com" }
  }

  assert {
    condition     = length(google_pubsub_topic.this) == 0 && length(google_pubsub_subscription.this) == 0 && length(google_pubsub_topic.dead_letter) == 0 && length(google_pubsub_subscription.dead_letter) == 0
    error_message = "enabled = false must create no topic or subscription."
  }
  assert {
    condition     = length(google_pubsub_topic_iam_member.publishers) == 0 && length(google_pubsub_subscription_iam_member.subscribers) == 0 && length(google_pubsub_topic_iam_member.dead_letter_service_agent) == 0 && length(google_pubsub_subscription_iam_member.dead_letter_service_agent) == 0 && length(data.google_project.this) == 0
    error_message = "enabled = false must create no binding and read nothing."
  }
  assert {
    condition     = output.topic_id == null && output.topic_name == null && output.subscription_ids == {} && output.subscription_names == {} && output.dead_letter_topic_id == null && output.dead_letter_subscription_id == null
    error_message = "every output must be null or empty when disabled."
  }
}

run "adopts_existing_name" {
  command = plan
  variables { name_override = "orders.tasks" }

  assert {
    condition     = google_pubsub_topic.this[0].name == "orders.tasks" && google_pubsub_topic.this[0].labels["component"] == "orders"
    error_message = "name_override must be used verbatim, with labels still applied."
  }
}

run "complete_configuration" {
  command = plan
  variables {
    deletion_protection = { enabled = false }
    encryption          = { kms_key_name = "projects/acme-kms/locations/us-east1/keyRings/pubsub/cryptoKeys/orders" }
    dead_letter         = { retention_days = 14 }
    publishers          = { api = "serviceAccount:api@acme-uat.iam.gserviceaccount.com" }
    subscriptions = {
      workers = {
        ack_deadline_seconds         = 300
        message_retention_days       = 3
        retain_acked_messages        = true
        expire_after_idle_days       = 30
        max_delivery_attempts        = 10
        minimum_backoff_seconds      = 30
        maximum_backoff_seconds      = 300
        enable_message_ordering      = true
        enable_exactly_once_delivery = true
        filter                       = "attributes.kind = \"task\""
        subscribers                  = { worker = "serviceAccount:worker@acme-uat.iam.gserviceaccount.com", scaler = "serviceAccount:keda@acme-uat.iam.gserviceaccount.com" }
      }
      audit = {}
    }
  }

  assert {
    condition     = google_pubsub_topic.this[0].deletion_policy == "DELETE" && google_pubsub_subscription.this["workers"].deletion_policy == "DELETE" && google_pubsub_topic.dead_letter[0].deletion_policy == "DELETE"
    error_message = "deletion protection must be switchable off for scratch environments."
  }
  assert {
    condition     = google_pubsub_topic.this[0].kms_key_name == "projects/acme-kms/locations/us-east1/keyRings/pubsub/cryptoKeys/orders" && google_pubsub_topic.dead_letter[0].kms_key_name == google_pubsub_topic.this[0].kms_key_name
    error_message = "the key must encrypt the topic and the dead-letter topic."
  }
  assert {
    condition     = google_pubsub_subscription.this["workers"].ack_deadline_seconds == 300 && google_pubsub_subscription.this["workers"].message_retention_duration == "259200s" && google_pubsub_subscription.this["workers"].retain_acked_messages == true
    error_message = "ack deadline and retention must be passed through."
  }
  assert {
    condition     = google_pubsub_subscription.this["workers"].expiration_policy[0].ttl == "2592000s"
    error_message = "expire_after_idle_days must set the expiration ttl."
  }
  assert {
    condition     = google_pubsub_subscription.this["workers"].dead_letter_policy[0].max_delivery_attempts == 10 && google_pubsub_subscription.this["workers"].retry_policy[0].minimum_backoff == "30s" && google_pubsub_subscription.this["workers"].retry_policy[0].maximum_backoff == "300s"
    error_message = "delivery attempts and backoff must be passed through."
  }
  assert {
    condition     = google_pubsub_subscription.this["workers"].enable_message_ordering == true && google_pubsub_subscription.this["workers"].enable_exactly_once_delivery == true && google_pubsub_subscription.this["workers"].filter == "attributes.kind = \"task\""
    error_message = "ordering, exactly-once delivery and the filter must be passed through."
  }
  assert {
    condition     = google_pubsub_subscription.dead_letter[0].message_retention_duration == "1209600s"
    error_message = "dead_letter.retention_days must set the dead-letter subscription's retention."
  }
  assert {
    condition     = length(google_pubsub_topic_iam_member.publishers) == 1 && google_pubsub_topic_iam_member.publishers["api"].role == "roles/pubsub.publisher" && google_pubsub_topic_iam_member.publishers["api"].topic == "acme-uat-orders-tasks"
    error_message = "publishers get roles/pubsub.publisher on the topic, keyed by member name."
  }
  assert {
    condition     = length(google_pubsub_subscription_iam_member.subscribers) == 2 && google_pubsub_subscription_iam_member.subscribers["workers/scaler"].subscription == "projects/acme-uat/subscriptions/acme-uat-orders-tasks-workers" && google_pubsub_subscription_iam_member.subscribers["workers/scaler"].role == "roles/pubsub.subscriber"
    error_message = "subscribers get roles/pubsub.subscriber on their subscription, keyed <subscription>/<member name>."
  }
  assert {
    condition     = length(google_pubsub_subscription_iam_member.dead_letter_service_agent) == 2
    error_message = "the service agent must subscribe to every source subscription."
  }
}

run "no_push_and_no_topic_retention_by_default" {
  command = plan
  variables {
    subscriptions = { workers = {} }
  }

  assert {
    condition     = length(google_pubsub_subscription.this["workers"].push_config) == 0
    error_message = "a subscription is pull unless push is set."
  }
  assert {
    condition     = google_pubsub_topic.this[0].message_retention_duration == null && google_pubsub_topic.dead_letter[0].message_retention_duration == null
    error_message = "neither topic retains messages by default."
  }
  assert {
    condition     = google_pubsub_topic.dead_letter[0].name == "acme-uat-orders-tasks-dead-letter" && google_pubsub_subscription.dead_letter[0].name == "acme-uat-orders-tasks-dead-letter"
    error_message = "the dead-letter topic and subscription are <topic>-dead-letter by default."
  }
}

run "adopted_push_subscription" {
  command = plan
  variables {
    name_override          = "studio-outbox"
    message_retention_days = 1
    subscriptions = {
      publisher = {
        ack_deadline_seconds  = 120
        max_delivery_attempts = 10
        push = {
          endpoint              = "https://studio-publisher-abc123-ue.a.run.app/pubsub/outbox"
          service_account_email = "studio-push@acme-uat.iam.gserviceaccount.com"
          audience              = "studio-push"
        }
      }
    }
    dead_letter = { name_override = "studio-outbox-dead", topic_retention_days = 7 }
  }

  assert {
    condition     = google_pubsub_topic.this[0].message_retention_duration == "86400s"
    error_message = "message_retention_days must set the topic's retention."
  }
  assert {
    condition     = google_pubsub_subscription.this["publisher"].name == "studio-outbox-publisher"
    error_message = "subscription names stay <topic>-<key>, so an adopted one keeps its name."
  }
  assert {
    condition     = google_pubsub_subscription.this["publisher"].push_config[0].push_endpoint == "https://studio-publisher-abc123-ue.a.run.app/pubsub/outbox" && google_pubsub_subscription.this["publisher"].push_config[0].oidc_token[0].service_account_email == "studio-push@acme-uat.iam.gserviceaccount.com" && google_pubsub_subscription.this["publisher"].push_config[0].oidc_token[0].audience == "studio-push"
    error_message = "push must POST to the endpoint with an OIDC token for the service account and audience."
  }
  assert {
    condition     = google_pubsub_topic.dead_letter[0].name == "studio-outbox-dead" && google_pubsub_subscription.dead_letter[0].name == "studio-outbox-dead" && google_pubsub_topic.dead_letter[0].message_retention_duration == "604800s"
    error_message = "dead_letter.name_override must name the dead-letter topic and subscription, and topic_retention_days set the topic's retention."
  }
}

run "push_subscription_default_shape" {
  command = plan
  variables {
    subscriptions = {
      publisher = {
        push = {
          endpoint              = "https://orders-api-abc123-ue.a.run.app/pubsub/tasks"
          service_account_email = "acme-uat-orders-push@acme-uat.iam.gserviceaccount.com"
        }
      }
    }
  }

  assert {
    condition     = length(google_pubsub_subscription.this["publisher"].push_config) == 1 && length(google_pubsub_subscription.this["publisher"].push_config[0].oidc_token) == 1
    error_message = "a push subscription must always authenticate with an OIDC token."
  }
  assert {
    condition     = google_pubsub_subscription.this["publisher"].push_config[0].oidc_token[0].service_account_email == "acme-uat-orders-push@acme-uat.iam.gserviceaccount.com" && google_pubsub_subscription.this["publisher"].push_config[0].oidc_token[0].audience == null
    error_message = "the OIDC token is for push.service_account_email, and its audience defaults to the endpoint URL (null)."
  }
}

run "message_storage_policy_for_residency" {
  command = plan
  variables {
    subscriptions          = { workers = {} }
    message_storage_policy = { allowed_persistence_regions = ["us-east1", "us-central1"], enforce_in_transit = true }
  }

  assert {
    condition     = google_pubsub_topic.this[0].message_storage_policy[0].allowed_persistence_regions == toset(["us-east1", "us-central1"]) && google_pubsub_topic.this[0].message_storage_policy[0].enforce_in_transit == true
    error_message = "message_storage_policy must restrict where the topic stores messages."
  }
  assert {
    condition     = google_pubsub_topic.dead_letter[0].message_storage_policy[0].allowed_persistence_regions == toset(["us-east1", "us-central1"])
    error_message = "the dead-letter topic must keep messages in the same regions as the topic."
  }
}

run "message_storage_policy_enforce_in_transit_defaults_off" {
  command = plan
  variables {
    message_storage_policy = { allowed_persistence_regions = ["us-east1"] }
  }

  assert {
    condition     = google_pubsub_topic.this[0].message_storage_policy[0].enforce_in_transit == false
    error_message = "enforce_in_transit is off unless set."
  }
}

run "rejects_empty_message_storage_regions" {
  command = plan
  variables { message_storage_policy = { allowed_persistence_regions = [] } }
  expect_failures = [var.message_storage_policy]
}

run "rejects_invalid_message_storage_region" {
  command = plan
  variables { message_storage_policy = { allowed_persistence_regions = ["US"] } }
  expect_failures = [var.message_storage_policy]
}

run "rejects_http_push_endpoint" {
  command = plan
  variables {
    subscriptions = { publisher = { push = { endpoint = "http://example.com/push", service_account_email = "studio-push@acme-uat.iam.gserviceaccount.com" } } }
  }
  expect_failures = [var.subscriptions]
}

run "rejects_push_without_user_managed_account" {
  command = plan
  variables {
    subscriptions = { publisher = { push = { endpoint = "https://example.com/push", service_account_email = "123-compute@developer.gserviceaccount.com" } } }
  }
  expect_failures = [var.subscriptions]
}

run "rejects_topic_retention_over_31_days" {
  command = plan
  variables { message_retention_days = 32 }
  expect_failures = [var.message_retention_days]
}

run "rejects_bad_dead_letter_name_override" {
  command = plan
  variables { dead_letter = { name_override = "1bad" } }
  expect_failures = [var.dead_letter]
}

run "dead_letter_can_be_switched_off" {
  command = plan
  variables {
    dead_letter   = { enabled = false }
    subscriptions = { workers = {} }
  }

  assert {
    condition     = length(google_pubsub_topic.dead_letter) == 0 && length(google_pubsub_subscription.dead_letter) == 0 && length(google_pubsub_subscription.this["workers"].dead_letter_policy) == 0
    error_message = "dead_letter.enabled = false must create no dead-letter topic and set no dead-letter policy."
  }
  assert {
    condition     = length(google_pubsub_topic_iam_member.dead_letter_service_agent) == 0 && length(google_pubsub_subscription_iam_member.dead_letter_service_agent) == 0 && length(data.google_project.this) == 0
    error_message = "dead_letter.enabled = false must grant the service agent nothing."
  }
}

run "rejects_all_users_publisher" {
  command = plan
  variables { publishers = { everyone = "allUsers" } }
  expect_failures = [var.publishers]
}

run "rejects_all_authenticated_users_subscriber" {
  command = plan
  variables { subscriptions = { workers = { subscribers = { everyone = "allAuthenticatedUsers" } } } }
  expect_failures = [var.subscriptions]
}

run "rejects_reserved_subscription_key" {
  command = plan
  variables { subscriptions = { dead-letter = {} } }
  expect_failures = [var.subscriptions]
}

run "rejects_invalid_subscription_key" {
  command = plan
  variables { subscriptions = { Workers = {} } }
  expect_failures = [var.subscriptions]
}

run "rejects_short_ack_deadline" {
  command = plan
  variables { subscriptions = { workers = { ack_deadline_seconds = 5 } } }
  expect_failures = [var.subscriptions]
}

run "rejects_retention_over_31_days" {
  command = plan
  variables { subscriptions = { workers = { message_retention_days = 32 } } }
  expect_failures = [var.subscriptions]
}

run "rejects_zero_idle_expiry" {
  command = plan
  variables { subscriptions = { workers = { expire_after_idle_days = 0 } } }
  expect_failures = [var.subscriptions]
}

run "rejects_too_few_delivery_attempts" {
  command = plan
  variables { subscriptions = { workers = { max_delivery_attempts = 4 } } }
  expect_failures = [var.subscriptions]
}

run "rejects_inverted_backoff" {
  command = plan
  variables { subscriptions = { workers = { minimum_backoff_seconds = 300, maximum_backoff_seconds = 30 } } }
  expect_failures = [var.subscriptions]
}

run "rejects_dead_letter_topic_retention_over_31_days" {
  command = plan
  variables { dead_letter = { topic_retention_days = 40 } }
  expect_failures = [var.dead_letter]
}

run "rejects_dead_letter_retention_over_31_days" {
  command = plan
  variables { dead_letter = { retention_days = 40 } }
  expect_failures = [var.dead_letter]
}

run "rejects_short_kms_key_name" {
  command = plan
  variables { encryption = { kms_key_name = "orders" } }
  expect_failures = [var.encryption]
}

run "rejects_invalid_project_id" {
  command = plan
  variables { project_id = "Bad_Project" }
  expect_failures = [var.project_id]
}

run "rejects_goog_prefixed_name" {
  command = plan
  variables { name_override = "google-tasks" }
  expect_failures = [google_pubsub_topic.this[0]]
}
