output "dataset_id" {
  description = "Dataset ID, the name tables and queries use (<prefix>_<name>, underscores). Null when the module is disabled."
  value       = one(google_bigquery_dataset.this[*].dataset_id)
}

output "id" {
  description = "Dataset resource id, projects/<project>/datasets/<dataset_id>. Null when the module is disabled."
  value       = one(google_bigquery_dataset.this[*].id)
}

output "self_link" {
  description = "Dataset self link. Null when the module is disabled."
  value       = one(google_bigquery_dataset.this[*].self_link)
}
