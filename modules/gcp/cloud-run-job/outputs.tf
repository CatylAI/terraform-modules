output "name" {
  description = "Job name, for gcloud run jobs execute. Null when the module is disabled."
  value       = one(google_cloud_run_v2_job.this[*].name)
}

output "id" {
  description = "Job id, projects/<project>/locations/<region>/jobs/<name>. Null when the module is disabled."
  value       = one(google_cloud_run_v2_job.this[*].id)
}

output "service_account" {
  description = "Email of the identity the job runs as, for granting it access elsewhere. Null when the module is disabled."
  value       = var.enabled ? var.service_account : null
}

output "schedule_id" {
  description = "Cloud Scheduler job id. Null without a schedule or when the module is disabled."
  value       = one(google_cloud_scheduler_job.this[*].id)
}
