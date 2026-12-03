output "registry_uri" {
  description = "Image reference prefix; append /<image>:<tag>."
  value       = module.images.registry_uri
}
