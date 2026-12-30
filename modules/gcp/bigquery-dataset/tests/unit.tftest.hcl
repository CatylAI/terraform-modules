# The outputs are read at plan time, so computed values get realistic values during plan rather than
# the mock's random strings (or unknowns).
mock_provider "google" {
  mock_resource "google_bigquery_dataset" {
    override_during = plan
    defaults = {
      id        = "projects/acme-uat/datasets/acme_uat_orders_billing"
      self_link = "https://bigquery.googleapis.com/bigquery/v2/projects/acme-uat/datasets/acme_uat_orders_billing"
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
  name       = "billing"
  project_id = "acme-uat"
  location   = "us-east1"
}

run "dataset_secure_defaults" {
  command = plan

  assert {
    condition     = google_bigquery_dataset.this[0].dataset_id == "acme_uat_orders_billing" && google_bigquery_dataset.this[0].project == "acme-uat" && google_bigquery_dataset.this[0].location == "us-east1"
    error_message = "the dataset ID must be <tenant>_<environment>_<component>_<name>, in project_id and location."
  }
  assert {
    condition     = google_bigquery_dataset.this[0].delete_contents_on_destroy == false
    error_message = "destroy must refuse while the dataset holds tables."
  }
  assert {
    condition     = google_bigquery_dataset.this[0].deletion_policy == "PREVENT"
    error_message = "the dataset must be deletion-protected by default."
  }
  assert {
    condition     = length(google_bigquery_dataset_iam_member.access) == 0
    error_message = "nobody is granted anything by default."
  }
  assert {
    condition     = google_bigquery_dataset.this[0].max_time_travel_hours == "168"
    error_message = "time travel keeps the full seven days by default."
  }
  assert {
    condition     = length(google_bigquery_dataset.this[0].default_encryption_configuration) == 0
    error_message = "Google-managed keys by default."
  }
}

run "retention_bounded_by_default" {
  command = plan

  assert {
    condition     = google_bigquery_dataset.this[0].default_partition_expiration_ms == 400 * 86400000
    error_message = "partitions expire after 400 days by default (MS-14.3)."
  }
  assert {
    condition     = google_bigquery_dataset.this[0].default_table_expiration_ms == null
    error_message = "tables never expire by default: a table is live current-state data (MS-14.3, ADR-0021)."
  }
}

run "billing_history_override" {
  command = plan
  variables {
    location  = "US"
    retention = { partition_expiration_days = 730 }
  }

  assert {
    condition     = google_bigquery_dataset.this[0].location == "US"
    error_message = "a multi-region location must still be accepted, for a billing export that backfills history."
  }
  assert {
    condition     = google_bigquery_dataset.this[0].default_table_expiration_ms == null && google_bigquery_dataset.this[0].default_partition_expiration_ms == 730 * 86400000
    error_message = "a billing export keeps its table (the default) and drops partitions after partition_expiration_days."
  }
}

run "table_expiration_override" {
  command = plan
  variables {
    retention = { table_expiration_days = 30 }
  }

  assert {
    condition     = google_bigquery_dataset.this[0].default_table_expiration_ms == 30 * 86400000 && google_bigquery_dataset.this[0].default_partition_expiration_ms == 400 * 86400000
    error_message = "table_expiration_days above 0 must set table expiration and keep partition expiration."
  }
}

run "partition_expiration_off" {
  command = plan
  variables {
    retention = { partition_expiration_days = 0 }
  }

  assert {
    condition     = google_bigquery_dataset.this[0].default_partition_expiration_ms == null
    error_message = "partition_expiration_days = 0 must turn partition expiration off."
  }
}

run "labels" {
  command = plan
  variables {
    context = { tenant = "acme", environment = "uat", component = "orders", repo = "orders-service", labels = { team = "finance" } }
  }

  assert {
    condition     = google_bigquery_dataset.this[0].labels["managed-by"] == "terraform" && google_bigquery_dataset.this[0].labels["module"] == "gcp-bigquery-dataset" && google_bigquery_dataset.this[0].labels["team"] == "finance"
    error_message = "labels must be applied to the dataset (MS-3.4)."
  }
}

run "access_bindings" {
  command = plan
  variables {
    access = {
      read  = { role = "roles/bigquery.dataViewer", members = { finance = "group:finance@example.com", agent = "serviceAccount:agent@acme-uat.iam.gserviceaccount.com" } }
      write = { role = "roles/bigquery.dataEditor", members = { loader = "serviceAccount:loader@acme-uat.iam.gserviceaccount.com" } }
    }
  }

  assert {
    condition     = length(google_bigquery_dataset_iam_member.access) == 3
    error_message = "every member gets its own binding."
  }
  assert {
    condition     = google_bigquery_dataset_iam_member.access["read/finance"].role == "roles/bigquery.dataViewer" && google_bigquery_dataset_iam_member.access["read/finance"].member == "group:finance@example.com"
    error_message = "bindings are keyed <binding>/<member name> and carry the role and member."
  }
  assert {
    condition     = google_bigquery_dataset_iam_member.access["write/loader"].dataset_id == "acme_uat_orders_billing" && google_bigquery_dataset_iam_member.access["write/loader"].project == "acme-uat"
    error_message = "bindings must target this dataset."
  }
}

run "outputs" {
  command = plan

  assert {
    condition     = output.dataset_id == "acme_uat_orders_billing" && output.id == "projects/acme-uat/datasets/acme_uat_orders_billing" && endswith(output.self_link, "/datasets/acme_uat_orders_billing")
    error_message = "outputs must be the dataset's ID, resource id and self link."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables {
    enabled = false
    access  = { read = { role = "roles/bigquery.dataViewer", members = { finance = "group:finance@example.com" } } }
  }

  assert {
    condition     = length(google_bigquery_dataset.this) == 0 && length(google_bigquery_dataset_iam_member.access) == 0
    error_message = "enabled = false must create nothing."
  }
  assert {
    condition     = output.dataset_id == null && output.id == null && output.self_link == null
    error_message = "every output must be null when disabled."
  }
}

run "adopts_existing_name" {
  command = plan
  variables { name_override = "legacy_billing_export" }

  assert {
    condition     = google_bigquery_dataset.this[0].dataset_id == "legacy_billing_export"
    error_message = "name_override must be used verbatim."
  }
}

run "complete_configuration" {
  command = plan
  variables {
    location              = "us-east1"
    description           = "Billing export"
    retention             = { partition_expiration_days = 730, table_expiration_days = 0 }
    time_travel_hours     = 48
    storage_billing_model = "PHYSICAL"
    encryption            = { kms_key_name = "projects/acme-uat/locations/us-east1/keyRings/bq/cryptoKeys/billing" }
    deletion_protection   = { enabled = false }
  }

  assert {
    condition     = google_bigquery_dataset.this[0].location == "us-east1" && google_bigquery_dataset.this[0].description == "Billing export"
    error_message = "location and description must be passed through."
  }
  assert {
    condition     = google_bigquery_dataset.this[0].default_partition_expiration_ms == 730 * 86400000 && google_bigquery_dataset.this[0].default_table_expiration_ms == null
    error_message = "retention must be passed through."
  }
  assert {
    condition     = google_bigquery_dataset.this[0].max_time_travel_hours == "48" && google_bigquery_dataset.this[0].storage_billing_model == "PHYSICAL"
    error_message = "time travel and billing model must be passed through."
  }
  assert {
    condition     = google_bigquery_dataset.this[0].default_encryption_configuration[0].kms_key_name == "projects/acme-uat/locations/us-east1/keyRings/bq/cryptoKeys/billing"
    error_message = "encryption.kms_key_name must be passed through."
  }
  assert {
    condition     = google_bigquery_dataset.this[0].deletion_policy == "DELETE" && google_bigquery_dataset.this[0].delete_contents_on_destroy == false
    error_message = "deletion protection must be switchable off, and contents are still never deleted."
  }
}

run "rejects_invalid_project_id" {
  command = plan
  variables { project_id = "Bad_Project" }
  expect_failures = [var.project_id]
}

run "rejects_invalid_location" {
  command = plan
  variables { location = "us" }
  expect_failures = [var.location]
}

run "rejects_negative_retention" {
  command = plan
  variables { retention = { partition_expiration_days = -1 } }
  expect_failures = [var.retention]
}

run "rejects_fractional_table_retention" {
  command = plan
  variables { retention = { table_expiration_days = 1.5 } }
  expect_failures = [var.retention]
}

run "rejects_invalid_time_travel" {
  command = plan
  variables { time_travel_hours = 24 }
  expect_failures = [var.time_travel_hours]
}

run "rejects_invalid_storage_billing_model" {
  command = plan
  variables { storage_billing_model = "COMPRESSED" }
  expect_failures = [var.storage_billing_model]
}

run "rejects_unknown_access_role" {
  command = plan
  variables { access = { admin = { role = "roles/bigquery.admin", members = { ops = "group:ops@example.com" } } } }
  expect_failures = [var.access]
}

run "rejects_public_access" {
  command = plan
  variables { access = { read = { role = "roles/bigquery.dataViewer", members = { everyone = "allUsers" } } } }
  expect_failures = [var.access]
}

run "rejects_public_access_behind_a_prefix" {
  command = plan
  variables { access = { read = { role = "roles/bigquery.dataViewer", members = { everyone = "iamMember:allUsers" } } } }
  expect_failures = [var.access]
}

run "rejects_public_access_for_any_signed_in_user" {
  command = plan
  variables { access = { read = { role = "roles/bigquery.dataViewer", members = { everyone = "iamMember:allAuthenticatedUsers" } } } }
  expect_failures = [var.access]
}

run "rejects_empty_members" {
  command = plan
  variables { access = { read = { role = "roles/bigquery.dataViewer", members = {} } } }
  expect_failures = [var.access]
}

run "rejects_invalid_kms_key" {
  command = plan
  variables { encryption = { kms_key_name = "billing-key" } }
  expect_failures = [var.encryption]
}

run "rejects_invalid_dataset_id" {
  command = plan
  variables { name_override = "legacy-billing" }
  expect_failures = [google_bigquery_dataset.this[0]]
}
