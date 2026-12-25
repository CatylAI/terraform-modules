output "secret_reference" {
  description = "Secret Manager reference, projects/<p>/secrets/<s>, to hand to consumers."
  value       = module.secret.id
}
