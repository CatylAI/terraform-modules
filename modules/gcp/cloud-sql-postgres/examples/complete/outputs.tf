output "iam_user_names" {
  description = "Postgres user name per IAM user."
  value       = module.postgres.iam_user_names
}
