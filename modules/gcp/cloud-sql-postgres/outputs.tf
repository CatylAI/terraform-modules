output "instance_name" {
  description = "Instance name. Null when the module is disabled."
  value       = one(google_sql_database_instance.this[*].name)
}

output "connection_name" {
  description = "Connection name, <project>:<region>:<instance>, for the Cloud SQL Auth Proxy and connectors. Null when the module is disabled."
  value       = one(google_sql_database_instance.this[*].connection_name)
}

output "private_ip_address" {
  description = "Private IPv4 address of the instance. Null when the module is disabled."
  value       = one(google_sql_database_instance.this[*].private_ip_address)
}

output "self_link" {
  description = "Instance self link. Null when the module is disabled."
  value       = one(google_sql_database_instance.this[*].self_link)
}

output "database_names" {
  description = "Names of the databases created. Empty when the module is disabled."
  value       = sort(keys(google_sql_database.this))
}

output "iam_user_names" {
  description = "Postgres user name of each IAM user, keyed like var.iam_users: what a client passes as the user when connecting. Empty when the module is disabled."
  value       = { for key, u in google_sql_user.iam : key => u.name }
}

output "iam_members" {
  description = "Members of var.iam_users, sorted, for the root to grant roles/cloudsql.client and roles/cloudsql.instanceUser on the project. Empty when the module is disabled."
  value       = sort([for key, u in var.iam_users : u.member if var.enabled])
}
