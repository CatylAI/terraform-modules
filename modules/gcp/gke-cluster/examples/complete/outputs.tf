output "workload_identity_pool" {
  description = "Workload Identity pool for Kubernetes service account bindings."
  value       = module.cluster.workload_identity_pool
}
