# The outputs are read at plan time, so the container's computed id gets a realistic value during
# plan rather than the mock's random string (or unknown).
mock_provider "google" {
  mock_resource "google_secret_manager_secret" {
    override_during = plan
    defaults = {
      id = "projects/acme-uat/secrets/acme-uat-orders-db-dsn"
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
  name       = "db-dsn"
  project_id = "acme-uat"
}

run "secure_defaults" {
  command = plan

  assert {
    condition     = google_secret_manager_secret.this[0].secret_id == "acme-uat-orders-db-dsn"
    error_message = "secret id must follow <tenant>-<environment>-<component>-<name>."
  }
  assert {
    condition     = google_secret_manager_secret.this[0].project == "acme-uat"
    error_message = "the container must be created in project_id."
  }
  assert {
    condition     = google_secret_manager_secret.this[0].deletion_policy == "PREVENT"
    error_message = "the container must be deletion-protected by default."
  }
  assert {
    condition     = google_secret_manager_secret.this[0].version_destroy_ttl == "86400s"
    error_message = "destroyed versions must stay restorable for one day by default."
  }
  assert {
    condition     = length(google_secret_manager_secret.this[0].replication[0].auto) == 1 && length(google_secret_manager_secret.this[0].replication[0].user_managed) == 0
    error_message = "replication must be automatic by default."
  }
  assert {
    condition     = length(google_secret_manager_secret.this[0].replication[0].auto[0].customer_managed_encryption) == 0
    error_message = "Google-managed encryption by default."
  }
  assert {
    condition     = length(google_secret_manager_secret_iam_member.access) == 0
    error_message = "nobody may read or write the container by default."
  }
  assert {
    condition     = length(google_secret_manager_secret.this[0].rotation) == 0 && length(google_secret_manager_secret.this[0].topics) == 0
    error_message = "rotation is off by default, with no notification topic: it needs a rotator."
  }
}

run "rotation_enabled" {
  command = plan
  variables {
    rotation = {
      enabled            = true
      period             = "2592000s"
      next_rotation_time = "2027-01-01T00:00:00Z"
      topic_id           = "projects/acme-uat/topics/secret-rotation"
    }
  }

  assert {
    condition     = google_secret_manager_secret.this[0].rotation[0].rotation_period == "2592000s" && google_secret_manager_secret.this[0].rotation[0].next_rotation_time == "2027-01-01T00:00:00Z"
    error_message = "rotation must carry the period and the first rotation time."
  }
  assert {
    condition     = length(google_secret_manager_secret.this[0].topics) == 1 && google_secret_manager_secret.this[0].topics[0].name == "projects/acme-uat/topics/secret-rotation"
    error_message = "rotation must publish to topic_id."
  }
}

run "rotation_settings_ignored_while_disabled" {
  command = plan
  variables {
    rotation = { period = "2592000s", topic_id = "projects/acme-uat/topics/secret-rotation" }
  }

  assert {
    condition     = length(google_secret_manager_secret.this[0].rotation) == 0 && length(google_secret_manager_secret.this[0].topics) == 0
    error_message = "rotation settings must have no effect until rotation.enabled is true."
  }
}

run "naming_and_labels" {
  command = plan
  variables {
    context = { tenant = "acme", environment = "uat", component = "orders", repo = "orders-service", labels = { team = "platform" } }
  }

  assert {
    condition     = google_secret_manager_secret.this[0].labels["managed-by"] == "terraform" && google_secret_manager_secret.this[0].labels["environment"] == "uat" && google_secret_manager_secret.this[0].labels["component"] == "orders" && google_secret_manager_secret.this[0].labels["module"] == "gcp-secret"
    error_message = "reserved labels must be applied (MS-3.4)."
  }
  assert {
    condition     = google_secret_manager_secret.this[0].labels["team"] == "platform"
    error_message = "caller labels must be applied alongside the reserved keys."
  }
}

run "outputs" {
  command = plan

  assert {
    condition     = output.id == "projects/acme-uat/secrets/acme-uat-orders-db-dsn"
    error_message = "id output must be the projects/<p>/secrets/<s> reference."
  }
  assert {
    condition     = output.secret_id == "acme-uat-orders-db-dsn"
    error_message = "secret_id output must be the short id."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables {
    enabled = false
    access  = { api = { role = "roles/secretmanager.secretAccessor", members = { api = "serviceAccount:api@acme-uat.iam.gserviceaccount.com" } } }
  }

  assert {
    condition     = length(google_secret_manager_secret.this) == 0 && length(google_secret_manager_secret_iam_member.access) == 0
    error_message = "enabled = false must create nothing."
  }
  assert {
    condition     = output.id == null && output.secret_id == null
    error_message = "every output must be null when disabled."
  }
}

run "adopts_existing_name" {
  command = plan
  variables { name_override = "ORDERS_DB_DSN" }

  assert {
    condition     = google_secret_manager_secret.this[0].secret_id == "ORDERS_DB_DSN" && google_secret_manager_secret.this[0].labels["component"] == "orders"
    error_message = "name_override must be used verbatim as the id, with labels still applied."
  }
}

run "name_prefix_replaces_computed_prefix" {
  command = plan
  variables {
    context = { tenant = "acme", environment = "uat", component = "orders", repo = "orders-service", name_prefix = "ord" }
  }

  assert {
    condition     = google_secret_manager_secret.this[0].secret_id == "ord-db-dsn"
    error_message = "context.name_prefix must replace <tenant>-<environment>-<component>."
  }
}

run "automatic_replication_with_customer_managed_key" {
  command = plan
  variables {
    encryption = { kms_key_name = "projects/acme-kms/locations/global/keyRings/secrets/cryptoKeys/orders" }
  }

  assert {
    condition     = google_secret_manager_secret.this[0].replication[0].auto[0].customer_managed_encryption[0].kms_key_name == "projects/acme-kms/locations/global/keyRings/secrets/cryptoKeys/orders"
    error_message = "encryption.kms_key_name must encrypt automatic replication."
  }
}

run "complete_configuration" {
  command = plan
  variables {
    deletion_protection = { enabled = false }
    version_destroy_ttl = null
    replication = {
      locations = {
        us-east1 = { kms_key_name = "projects/acme-kms/locations/us-east1/keyRings/secrets/cryptoKeys/orders" }
        us-west1 = {}
      }
    }
    access = {
      api = {
        role    = "roles/secretmanager.secretAccessor"
        members = { api = "serviceAccount:api@acme-uat.iam.gserviceaccount.com", worker = "serviceAccount:worker@acme-uat.iam.gserviceaccount.com" }
      }
      rotation = {
        role    = "roles/secretmanager.secretVersionAdder"
        members = { rotator = "serviceAccount:rotator@acme-uat.iam.gserviceaccount.com" }
      }
    }
  }

  assert {
    condition     = google_secret_manager_secret.this[0].deletion_policy == "DELETE"
    error_message = "deletion protection must be switchable off for scratch environments."
  }
  assert {
    condition     = google_secret_manager_secret.this[0].version_destroy_ttl == null
    error_message = "version_destroy_ttl = null must destroy versions at once."
  }
  assert {
    condition     = length(google_secret_manager_secret.this[0].replication[0].auto) == 0 && length(google_secret_manager_secret.this[0].replication[0].user_managed[0].replicas) == 2
    error_message = "pinned locations must replace automatic replication, one replica per location."
  }
  assert {
    condition     = length([for r in google_secret_manager_secret.this[0].replication[0].user_managed[0].replicas : r if r.location == "us-east1" && length(r.customer_managed_encryption) == 1]) == 1
    error_message = "a location's kms_key_name must encrypt that replica."
  }
  assert {
    condition     = length([for r in google_secret_manager_secret.this[0].replication[0].user_managed[0].replicas : r if r.location == "us-west1" && length(r.customer_managed_encryption) == 0]) == 1
    error_message = "a location without kms_key_name must use Google-managed encryption."
  }
  assert {
    condition     = length(google_secret_manager_secret_iam_member.access) == 3 && contains(keys(google_secret_manager_secret_iam_member.access), "api/worker")
    error_message = "one additive IAM member per access member, keyed <binding>/<member name>."
  }
  assert {
    condition     = google_secret_manager_secret_iam_member.access["rotation/rotator"].role == "roles/secretmanager.secretVersionAdder"
    error_message = "each access member must carry its entry's role."
  }
  assert {
    condition     = alltrue([for b in google_secret_manager_secret_iam_member.access : b.project == "acme-uat" && b.secret_id == "acme-uat-orders-db-dsn"])
    error_message = "access bindings must be on this container."
  }
}

run "rejects_basic_role" {
  command = plan
  variables { access = { admins = { role = "roles/editor", members = { admins = "group:admins@example.com" } } } }
  expect_failures = [var.access]
}

run "rejects_non_secret_manager_role" {
  command = plan
  variables { access = { admins = { role = "roles/secretmanager.admin", members = { admins = "group:admins@example.com" } } } }
  expect_failures = [var.access]
}

run "rejects_all_users" {
  command = plan
  variables { access = { everyone = { role = "roles/secretmanager.secretAccessor", members = { everyone = "allUsers" } } } }
  expect_failures = [var.access]
}

run "rejects_all_authenticated_users" {
  command = plan
  variables { access = { everyone = { role = "roles/secretmanager.viewer", members = { api = "serviceAccount:api@acme-uat.iam.gserviceaccount.com", everyone = "allAuthenticatedUsers" } } } }
  expect_failures = [var.access]
}

run "rejects_empty_access_members" {
  command = plan
  variables { access = { nobody = { role = "roles/secretmanager.secretAccessor", members = {} } } }
  expect_failures = [var.access]
}

run "rejects_invalid_project_id" {
  command = plan
  variables { project_id = "Bad_Project" }
  expect_failures = [var.project_id]
}

run "rejects_invalid_location" {
  command = plan
  variables { replication = { locations = { US = {} } } }
  expect_failures = [var.replication]
}

run "rejects_short_replica_kms_key_name" {
  command = plan
  variables { replication = { locations = { us-east1 = { kms_key_name = "orders" } } } }
  expect_failures = [var.replication]
}

run "rejects_short_kms_key_name" {
  command = plan
  variables { encryption = { kms_key_name = "orders" } }
  expect_failures = [var.encryption]
}

run "rejects_automatic_key_with_pinned_locations" {
  command = plan
  variables {
    encryption  = { kms_key_name = "projects/acme-kms/locations/global/keyRings/secrets/cryptoKeys/orders" }
    replication = { locations = { us-east1 = {} } }
  }
  expect_failures = [var.encryption]
}

run "rejects_rotation_without_period" {
  command = plan
  variables {
    rotation = { enabled = true, next_rotation_time = "2027-01-01T00:00:00Z", topic_id = "projects/acme-uat/topics/secret-rotation" }
  }
  expect_failures = [var.rotation]
}

run "rejects_rotation_without_topic" {
  command = plan
  variables {
    rotation = { enabled = true, period = "2592000s", next_rotation_time = "2027-01-01T00:00:00Z" }
  }
  expect_failures = [var.rotation]
}

run "rejects_rotation_without_next_rotation_time" {
  command = plan
  variables {
    rotation = { enabled = true, period = "2592000s", topic_id = "projects/acme-uat/topics/secret-rotation" }
  }
  expect_failures = [var.rotation]
}

run "rejects_rotation_period_too_short" {
  command = plan
  variables { rotation = { period = "60s" } }
  expect_failures = [var.rotation]
}

run "rejects_malformed_rotation_period" {
  command = plan
  variables { rotation = { period = "30d" } }
  expect_failures = [var.rotation]
}

run "rejects_malformed_next_rotation_time" {
  command = plan
  variables { rotation = { next_rotation_time = "2027-01-01 00:00" } }
  expect_failures = [var.rotation]
}

run "rejects_malformed_rotation_topic" {
  command = plan
  variables { rotation = { topic_id = "secret-rotation" } }
  expect_failures = [var.rotation]
}

run "rejects_malformed_version_destroy_ttl" {
  command = plan
  variables { version_destroy_ttl = "1d" }
  expect_failures = [var.version_destroy_ttl]
}

run "rejects_invalid_name_override" {
  command = plan
  variables { name_override = "orders.db.dsn" }
  expect_failures = [google_secret_manager_secret.this[0]]
}
