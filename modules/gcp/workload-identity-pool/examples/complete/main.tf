# Every input exercised: a GitHub Actions provider and a Kubernetes provider in one pool. In a
# root, these values live in envs/<env>.tfvars, not here.
module "wif" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "platform"
    repo        = "platform-infra"
    labels      = { team = "platform" }
  }
  name          = "ci"
  name_override = null
  enabled       = true
  project_id    = "acme-uat"
  display_name  = "CI and agents"
  description   = "Signs GitHub Actions and the agents cluster in without keys."

  # Losing a provider by mistake would lock out CI, so removing one takes two applies.
  deletion_protection = { enabled = true, providers = true }

  oidc_providers = {
    github = {
      display_name = "GitHub Actions"
      issuer_uri   = "https://token.actions.githubusercontent.com"
      attribute_mapping = {
        "google.subject"                = "assertion.sub"
        "attribute.repository"          = "assertion.repository"
        "attribute.repository_owner_id" = "assertion.repository_owner_id"
        "attribute.repository_id"       = "assertion.repository_id"
        "attribute.ref"                 = "assertion.ref"
      }
      # 123456789 and 987654 stand for the numeric ids of the acme organisation and a second owner.
      attribute_condition = "assertion.repository_owner_id in ['123456789', '987654'] && assertion.ref == 'refs/heads/main'"
      allowed_audiences   = []
      disabled            = false
    }

    # A cluster whose issuer Google cannot reach (a private API server) uploads its public keys
    # instead: kubectl get --raw /openid/v1/jwks.
    k8s-cluster = {
      issuer_uri = "https://kubernetes.example.com"
      attribute_mapping = {
        "google.subject"            = "assertion.sub"
        "attribute.namespace"       = "assertion['kubernetes.io']['namespace']"
        "attribute.service_account" = "assertion['kubernetes.io']['serviceaccount']['name']"
      }
      attribute_condition = "assertion['kubernetes.io']['namespace'] == 'agents'"
      allowed_audiences   = ["acme-gcp-federation"]
      jwks_json = jsonencode({
        keys = [{
          kty = "RSA"
          alg = "RS256"
          use = "sig"
          kid = "example-key"
          n   = "replace-with-the-cluster-public-key-modulus"
          e   = "AQAB"
        }]
      })
    }
  }
}

# A principal set grants one repository, whichever workflow runs in it. 987654321 stands for the
# repository's numeric id (gh api repos/acme/app --jq .id), which survives a rename; a name does not.
resource "google_service_account_iam_member" "deployer" {
  service_account_id = "projects/acme-uat/serviceAccounts/deployer@acme-uat.iam.gserviceaccount.com"
  role               = "roles/iam.workloadIdentityUser"
  member             = "${module.wif.principal_sets["repository_id"]}987654321"
}
