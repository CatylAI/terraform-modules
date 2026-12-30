# A provider whose allowed audience is its own resource name, built from the pool's name. The name
# is unknown until the pool exists, so the module must not key a for_each on it or make the pool
# depend on oidc_providers. Planned by tests/same_apply.tftest.hcl with a mock provider, which
# leaves computed values unknown.
module "wif" {
  source = "../../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "platform"
    repo        = "platform-infra"
  }
  name       = "cluster"
  project_id = "acme-uat"

  oidc_providers = {
    k8s-cluster = {
      issuer_uri          = "https://kubernetes.example.com"
      attribute_mapping   = { "google.subject" = "assertion.sub" }
      attribute_condition = "assertion.sub == 'system:serviceaccount:agents:runner'"
      allowed_audiences   = ["//iam.googleapis.com/${module.wif.pool_name}/providers/k8s-cluster"]
    }
  }
}
