output "name" {
  description = "Database id, as a Firestore client or google_firestore_field takes it. Null when the module is disabled."
  value       = one(google_firestore_database.this[*].name)
}

output "id" {
  description = "Full resource name, projects/<project>/databases/<database>, as an IAM condition takes it. Null when the module is disabled."
  value       = one(google_firestore_database.this[*].id)
}

output "location" {
  description = "Location of the database. Null when the module is disabled."
  value       = one(google_firestore_database.this[*].location_id)
}
