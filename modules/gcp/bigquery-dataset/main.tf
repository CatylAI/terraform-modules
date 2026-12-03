module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "gcp-bigquery-dataset"
  name_override = var.name_override
}

locals {
  # BigQuery dataset IDs take letters, digits and underscores only. An adopted ID is used verbatim.
  dataset_id = var.name_override == null ? replace(module.context.name, "-", "_") : var.name_override

  day_ms = 24 * 60 * 60 * 1000

  access_members = var.enabled ? { for pair in flatten([
    for key, binding in var.access : [
      # Keyed by the caller's member name, never the member string: a principal created in the
      # same apply is unknown at plan time (MS-2.6). tests/same_apply.tftest.hcl holds this.
      for member_key, member in binding.members : { key = "${key}/${member_key}", role = binding.role, member = member }
    ]
  ]) : pair.key => { role = pair.role, member = pair.member } } : {}
}

resource "google_bigquery_dataset" "this" {
  count = var.enabled ? 1 : 0

  project                         = var.project_id
  dataset_id                      = local.dataset_id
  location                        = var.location
  description                     = var.description
  labels                          = module.context.labels
  default_partition_expiration_ms = var.retention.partition_expiration_days > 0 ? var.retention.partition_expiration_days * local.day_ms : null
  default_table_expiration_ms     = var.retention.table_expiration_days > 0 ? var.retention.table_expiration_days * local.day_ms : null
  max_time_travel_hours           = var.time_travel_hours
  storage_billing_model           = var.storage_billing_model
  delete_contents_on_destroy      = false
  deletion_policy                 = var.deletion_protection.enabled ? "PREVENT" : "DELETE"

  dynamic "default_encryption_configuration" {
    for_each = var.encryption.kms_key_name == null ? [] : [var.encryption.kms_key_name]
    content {
      kms_key_name = default_encryption_configuration.value
    }
  }

  lifecycle {
    precondition {
      condition     = can(regex("^[A-Za-z0-9_]+$", local.dataset_id)) && length(local.dataset_id) <= 1024
      error_message = "The dataset ID must be 1 to 1024 letters, digits and underscores. When adopting an existing dataset, set name_override to its ID (ADR-0013)."
    }
  }
}

# Every binding is a single IAM member, so the module adds grants and never takes over (or
# removes) a binding it did not create, such as the billing export's writer.
resource "google_bigquery_dataset_iam_member" "access" {
  for_each = local.access_members

  project    = var.project_id
  dataset_id = google_bigquery_dataset.this[0].dataset_id
  role       = each.value.role
  member     = each.value.member
}
