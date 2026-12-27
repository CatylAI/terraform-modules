# The pool and provider names are computed by the API, so the mock supplies realistic values at
# plan time. Every provider instance gets the same mocked name unless a run overrides it.
mock_provider "google" {
  override_during = plan

  mock_resource "google_iam_workload_identity_pool" {
    defaults = {
      name = "projects/123456789012/locations/global/workloadIdentityPools/acme-uat-platform-ci"
    }
  }

  mock_resource "google_iam_workload_identity_pool_provider" {
    defaults = {
      name = "projects/123456789012/locations/global/workloadIdentityPools/acme-uat-platform-ci/providers/mocked"
    }
  }
}

variables {
  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "platform"
    repo        = "platform-infra"
  }
  name       = "ci"
  project_id = "acme-uat"
  oidc_providers = {
    github = {
      issuer_uri = "https://token.actions.githubusercontent.com"
      attribute_mapping = {
        "google.subject"                = "assertion.sub"
        "attribute.repository"          = "assertion.repository"
        "attribute.repository_owner_id" = "assertion.repository_owner_id"
        "attribute.repository_id"       = "assertion.repository_id"
      }
      attribute_condition = "assertion.repository_owner_id == '123456789'"
    }
  }
}

run "secure_defaults" {
  command = plan

  assert {
    condition     = google_iam_workload_identity_pool.this[0].workload_identity_pool_id == "acme-uat-platform-ci"
    error_message = "pool id must follow <tenant>-<environment>-<component>-<name>."
  }
  assert {
    condition     = google_iam_workload_identity_pool.this[0].project == "acme-uat"
    error_message = "the pool must be created in project_id."
  }
  assert {
    condition     = google_iam_workload_identity_pool.this[0].deletion_policy == "PREVENT"
    error_message = "the pool must carry deletion_policy PREVENT by default, so removing the module call cannot delete it."
  }
  assert {
    condition     = google_iam_workload_identity_pool.this[0].disabled != true
    error_message = "the pool must be enabled."
  }
  assert {
    condition     = google_iam_workload_identity_pool_provider.this["github"].workload_identity_pool_provider_id == "github" && google_iam_workload_identity_pool_provider.this["github"].workload_identity_pool_id == "acme-uat-platform-ci"
    error_message = "the provider id must be the map key, inside the module's pool."
  }
  assert {
    condition     = google_iam_workload_identity_pool_provider.this["github"].attribute_condition == "assertion.repository_owner_id == '123456789'"
    error_message = "the attribute condition must be passed through verbatim."
  }
  assert {
    condition     = google_iam_workload_identity_pool_provider.this["github"].attribute_mapping["attribute.repository_owner_id"] == "assertion.repository_owner_id"
    error_message = "the attribute mapping must be passed through verbatim."
  }
  assert {
    condition     = google_iam_workload_identity_pool_provider.this["github"].oidc[0].issuer_uri == "https://token.actions.githubusercontent.com"
    error_message = "the provider must be an OIDC provider on the given issuer."
  }
  assert {
    condition     = length(google_iam_workload_identity_pool_provider.this["github"].oidc[0].allowed_audiences) == 0
    error_message = "allowed_audiences must default to empty, so the token audience must be the provider's own resource name."
  }
  assert {
    condition     = google_iam_workload_identity_pool_provider.this["github"].oidc[0].jwks_json == null
    error_message = "jwks_json must default to null, so keys come from the issuer's discovery document."
  }
  assert {
    condition     = google_iam_workload_identity_pool_provider.this["github"].disabled != true
    error_message = "providers must be enabled by default."
  }
  assert {
    condition     = google_iam_workload_identity_pool_provider.this["github"].deletion_policy == "DELETE"
    error_message = "providers must be unprotected by default, so removing one revokes its trust in one apply."
  }
  assert {
    condition     = google_iam_workload_identity_pool.this[0].display_name == null && google_iam_workload_identity_pool.this[0].description == null && google_iam_workload_identity_pool_provider.this["github"].display_name == null
    error_message = "names shown in the console are unset by default."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables { enabled = false }

  assert {
    condition     = length(google_iam_workload_identity_pool.this) == 0 && length(google_iam_workload_identity_pool_provider.this) == 0
    error_message = "enabled = false must create nothing."
  }
  assert {
    condition     = output.pool_name == null && output.pool_id == null && output.provider_names == {} && output.principal_sets == {}
    error_message = "outputs must be null (or empty) when disabled."
  }
}

run "adopts_existing_name" {
  command = plan
  variables { name_override = "github-actions" }

  assert {
    condition     = google_iam_workload_identity_pool.this[0].workload_identity_pool_id == "github-actions" && google_iam_workload_identity_pool_provider.this["github"].workload_identity_pool_id == "github-actions"
    error_message = "name_override must be used verbatim as the pool id, and providers must follow it."
  }
}

# The next two runs hold the attribute values of pools that existed before the module. What they
# cannot show is state: an adoption still needs a plan against it (README).
run "adopts_github_pool_with_two_owners" {
  command = plan
  variables {
    name_override       = "github"
    display_name        = "GitHub Actions"
    deletion_protection = { enabled = true, providers = true }
    oidc_providers = {
      github-actions = {
        display_name = "GitHub Actions OIDC"
        issuer_uri   = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"             = "assertion.sub"
          "attribute.repository"       = "assertion.repository"
          "attribute.repository_owner" = "assertion.repository_owner"
          "attribute.repository_id"    = "assertion.repository_id"
          "attribute.environment"      = "assertion.environment"
        }
        attribute_condition = "assertion.repository_owner_id in ${jsonencode(["123456789", "987654"])}"
      }
    }
  }

  assert {
    condition     = google_iam_workload_identity_pool.this[0].display_name == "GitHub Actions" && google_iam_workload_identity_pool.this[0].description == null && google_iam_workload_identity_pool.this[0].disabled == null
    error_message = "the pool must keep its display name, and send nothing it did not set before."
  }
  assert {
    condition     = google_iam_workload_identity_pool_provider.this["github-actions"].attribute_condition == "assertion.repository_owner_id in [\"123456789\",\"987654\"]" && length(google_iam_workload_identity_pool_provider.this["github-actions"].attribute_mapping) == 5
    error_message = "the provider must keep its condition and mapping byte for byte."
  }
  assert {
    condition     = google_iam_workload_identity_pool_provider.this["github-actions"].display_name == "GitHub Actions OIDC" && google_iam_workload_identity_pool_provider.this["github-actions"].disabled == null
    error_message = "the provider must keep its display name, and send nothing it did not set before."
  }
}

run "adopts_private_cluster_pool" {
  command = plan
  variables {
    name_override = "lab-cluster"
    description   = "Trusts the cluster's service-account issuer."
    oidc_providers = {
      k3s-oidc = {
        issuer_uri          = "https://kubernetes.default.svc.cluster.local"
        attribute_mapping   = { "google.subject" = "assertion.sub" }
        attribute_condition = "assertion.sub in ${jsonencode(["system:serviceaccount:agents:runner"])}"
        allowed_audiences   = ["//iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/lab-cluster/providers/k3s-oidc"]
        jwks_json           = "{\n  \"keys\": [{ \"kty\": \"RSA\", \"n\": \"AQAB\", \"e\": \"AQAB\" }]\n}"
      }
    }
  }

  assert {
    condition     = google_iam_workload_identity_pool_provider.this["k3s-oidc"].oidc[0].jwks_json == "{\n  \"keys\": [{ \"kty\": \"RSA\", \"n\": \"AQAB\", \"e\": \"AQAB\" }]\n}"
    error_message = "jwks_json must be passed byte for byte, not re-encoded."
  }
  assert {
    condition     = google_iam_workload_identity_pool_provider.this["k3s-oidc"].oidc[0].allowed_audiences == tolist(["//iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/lab-cluster/providers/k3s-oidc"]) && google_iam_workload_identity_pool.this[0].description == "Trusts the cluster's service-account issuer."
    error_message = "the audience and the pool's description must be passed through."
  }
}

run "name_prefix_replaces_computed_prefix" {
  command = plan
  variables {
    context = { tenant = "acme", environment = "uat", component = "platform", repo = "platform-infra", name_prefix = "acme-shared" }
  }

  assert {
    condition     = google_iam_workload_identity_pool.this[0].workload_identity_pool_id == "acme-shared-ci"
    error_message = "context.name_prefix must replace <tenant>-<environment>-<component>."
  }
}

run "outputs_match_documented_format" {
  command = plan

  override_resource {
    target          = google_iam_workload_identity_pool_provider.this["github"]
    override_during = plan
    values = {
      name = "projects/123456789012/locations/global/workloadIdentityPools/acme-uat-platform-ci/providers/github"
    }
  }

  assert {
    condition     = output.pool_name == "projects/123456789012/locations/global/workloadIdentityPools/acme-uat-platform-ci"
    error_message = "pool_name must be the pool's full resource name."
  }
  assert {
    condition     = output.pool_id == "acme-uat-platform-ci"
    error_message = "pool_id must be the short pool id."
  }
  assert {
    condition     = output.provider_names == { github = "projects/123456789012/locations/global/workloadIdentityPools/acme-uat-platform-ci/providers/github" }
    error_message = "provider_names must map each provider key to its full resource name."
  }
  assert {
    condition = output.principal_sets == {
      repository          = "principalSet://iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/acme-uat-platform-ci/attribute.repository/"
      repository_id       = "principalSet://iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/acme-uat-platform-ci/attribute.repository_id/"
      repository_owner_id = "principalSet://iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/acme-uat-platform-ci/attribute.repository_owner_id/"
    }
    error_message = "principal_sets must hold principalSet://iam.googleapis.com/<pool name>/attribute.<name>/ for each mapped custom attribute, and nothing for google.* keys."
  }
  assert {
    condition     = "${output.principal_sets["repository_id"]}987654321" == "principalSet://iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/acme-uat-platform-ci/attribute.repository_id/987654321"
    error_message = "appending a repository id to the repository_id entry must give a valid IAM member, the rename-proof way to grant one repository."
  }
}

run "github_and_kubernetes_in_one_pool" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository"          = "assertion.repository"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id == '123456789' && assertion.repository == 'acme/app'"
      }
      k8s-cluster = {
        issuer_uri = "https://kubernetes.example.com"
        attribute_mapping = {
          "google.subject"            = "assertion.sub"
          "attribute.namespace"       = "assertion['kubernetes.io']['namespace']"
          "attribute.service_account" = "assertion['kubernetes.io']['serviceaccount']['name']"
        }
        attribute_condition = "assertion['kubernetes.io']['namespace'] == 'agents'"
        allowed_audiences   = ["acme-gcp-federation"]
        jwks_json           = "{\"keys\":[{\"kty\":\"RSA\",\"alg\":\"RS256\",\"use\":\"sig\",\"kid\":\"example\",\"n\":\"AQAB\",\"e\":\"AQAB\"}]}"
      }
    }
  }

  assert {
    condition     = length(google_iam_workload_identity_pool_provider.this) == 2
    error_message = "one provider per map entry."
  }
  assert {
    condition     = google_iam_workload_identity_pool_provider.this["k8s-cluster"].oidc[0].issuer_uri == "https://kubernetes.example.com" && google_iam_workload_identity_pool_provider.this["k8s-cluster"].oidc[0].allowed_audiences == tolist(["acme-gcp-federation"])
    error_message = "a Kubernetes issuer without repository_owner_id must be accepted, with its audiences."
  }
  assert {
    condition     = can(jsondecode(google_iam_workload_identity_pool_provider.this["k8s-cluster"].oidc[0].jwks_json).keys)
    error_message = "jwks_json must be passed through for an issuer Google cannot reach."
  }
  assert {
    condition     = toset(keys(output.principal_sets)) == toset(["repository", "repository_id", "repository_owner_id", "namespace", "service_account"])
    error_message = "principal_sets must cover the custom attributes of every provider in the pool."
  }
}

run "deletion_protection_can_be_switched_off" {
  command = plan
  variables { deletion_protection = { enabled = false } }

  assert {
    condition     = google_iam_workload_identity_pool.this[0].deletion_policy == "DELETE"
    error_message = "deletion_protection.enabled = false must set deletion_policy DELETE, so the pool can be torn down."
  }
  assert {
    condition     = google_iam_workload_identity_pool_provider.this["github"].disabled != true && google_iam_workload_identity_pool_provider.this["github"].attribute_condition == "assertion.repository_owner_id == '123456789'"
    error_message = "switching deletion protection off must leave the providers unchanged."
  }
}

run "provider_can_be_disabled" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id == '123456789'"
        disabled            = true
      }
    }
  }

  assert {
    condition     = google_iam_workload_identity_pool_provider.this["github"].disabled == true
    error_message = "disabled = true must disable the provider without deleting it."
  }
}

run "display_names_and_description" {
  command = plan
  variables {
    display_name = "CI"
    description  = "Signs CI in without keys."
    oidc_providers = {
      k8s-cluster = {
        issuer_uri          = "https://kubernetes.example.com"
        attribute_mapping   = { "google.subject" = "assertion.sub" }
        attribute_condition = "assertion.sub == 'system:serviceaccount:agents:runner'"
        display_name        = "Agents cluster"
      }
    }
  }

  assert {
    condition     = google_iam_workload_identity_pool.this[0].display_name == "CI" && google_iam_workload_identity_pool.this[0].description == "Signs CI in without keys."
    error_message = "the pool's display_name and description must be passed through."
  }
  assert {
    condition     = google_iam_workload_identity_pool_provider.this["k8s-cluster"].display_name == "Agents cluster"
    error_message = "a provider's display_name must be passed through."
  }
}

run "providers_can_be_protected" {
  command = plan
  variables { deletion_protection = { providers = true } }

  assert {
    condition     = google_iam_workload_identity_pool.this[0].deletion_policy == "PREVENT" && google_iam_workload_identity_pool_provider.this["github"].deletion_policy == "PREVENT"
    error_message = "deletion_protection.providers must protect every provider as well as the pool."
  }
}

run "rejects_protected_providers_in_an_unprotected_pool" {
  command = plan
  variables { deletion_protection = { enabled = false, providers = true } }
  expect_failures = [var.deletion_protection]
}

run "rejects_long_display_name" {
  command = plan
  variables { display_name = "A display name longer than thirty-two" }
  expect_failures = [var.display_name]
}

run "rejects_long_description" {
  command = plan
  variables { description = join("", [for i in range(257) : "x"]) }
  expect_failures = [var.description]
}

run "rejects_long_provider_display_name" {
  command = plan
  variables {
    oidc_providers = {
      k8s-cluster = {
        issuer_uri          = "https://kubernetes.example.com"
        attribute_mapping   = { "google.subject" = "assertion.sub" }
        attribute_condition = "assertion.sub == 'system:serviceaccount:agents:runner'"
        display_name        = "A display name longer than thirty-two"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "github_enterprise_issuer_gets_the_guard" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com/acme"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository == 'acme/app'"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_empty_condition" {
  command = plan
  variables {
    oidc_providers = {
      k8s-cluster = {
        issuer_uri          = "https://kubernetes.example.com"
        attribute_mapping   = { "google.subject" = "assertion.sub" }
        attribute_condition = "   "
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_null_condition" {
  command = plan
  variables {
    oidc_providers = {
      k8s-cluster = {
        issuer_uri          = "https://kubernetes.example.com"
        attribute_mapping   = { "google.subject" = "assertion.sub" }
        attribute_condition = null
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_github_condition_without_owner_id" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository"          = "assertion.repository"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository == 'acme/app'"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "accepts_github_mapping_without_owner_id" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"          = "assertion.sub"
          "attribute.repository_id" = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id == '123456789'"
      }
    }
  }

  assert {
    condition     = length(google_iam_workload_identity_pool_provider.this) == 1
    error_message = "the owner id pins the condition; mapping it as an attribute is optional."
  }
}

run "accepts_owner_id_with_nested_or" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id == '123456789' && (assertion.ref == 'refs/heads/main' || assertion.ref.startsWith('refs/tags/'))"
      }
    }
  }

  assert {
    condition     = length(google_iam_workload_identity_pool_provider.this) == 1
    error_message = "an || inside parentheses, under a top-level owner-id conjunct, must be accepted."
  }
}

run "accepts_owner_id_later_conjunct" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_id == '987654321' && assertion.repository_owner_id == \"123456789\""
      }
    }
  }

  assert {
    condition     = length(google_iam_workload_identity_pool_provider.this) == 1
    error_message = "the owner-id check may be any top-level conjunct, in either quote style."
  }
}

run "accepts_or_inside_string_literal" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id == '123456789' && assertion.workflow_ref.endsWith('||(?')"
      }
    }
  }

  assert {
    condition     = length(google_iam_workload_identity_pool_provider.this) == 1
    error_message = "operators inside string literals are not operators."
  }
}

run "rejects_owner_id_not_equal" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id != '123'"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_owner_id_or_true" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id == '123' || true"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_or_before_owner_id" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "true || assertion.repository_owner_id == '123'"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_owner_id_inside_parenthesised_or" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "(assertion.repository_owner_id == '123' || true)"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_owner_id_and_then_or" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id == '123' && assertion.ref == 'refs/heads/main' || true"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_owner_id_ternary" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id == '123' && true ? true : true"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_negated_owner_id" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "!(assertion.repository_owner_id == '123')"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_owner_id_as_name" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id == 'acme'"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_owner_id_unquoted" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id == 123"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "accepts_owner_id_in_list" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"          = "assertion.sub"
          "attribute.repository_id" = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id in ['123', '456'] && assertion.ref in ['refs/heads/main', 'refs/heads/release']"
      }
    }
  }

  assert {
    condition     = length(google_iam_workload_identity_pool_provider.this) == 1
    error_message = "several owners may be listed by numeric id."
  }
}

run "accepts_owner_id_in_jsonencoded_list" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"          = "assertion.sub"
          "attribute.repository_id" = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id in ${jsonencode(["123", "456"])}"
      }
    }
  }

  assert {
    condition     = length(google_iam_workload_identity_pool_provider.this) == 1
    error_message = "a list built with jsonencode must be accepted."
  }
}

run "rejects_owner_name_in_list" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"          = "assertion.sub"
          "attribute.repository_id" = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id in ['123', 'acme']"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_unquoted_owner_id_in_list" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"          = "assertion.sub"
          "attribute.repository_id" = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id in ['123', 456]"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_empty_owner_id_list" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"          = "assertion.sub"
          "attribute.repository_id" = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id in []"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_owner_id_list_or_true" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"          = "assertion.sub"
          "attribute.repository_id" = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id in ['123'] || true"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_owner_id_list_compared" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"          = "assertion.sub"
          "attribute.repository_id" = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id in ['123'] == false"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_owner_id_not_in_list" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"          = "assertion.sub"
          "attribute.repository_id" = "assertion.repository_id"
        }
        attribute_condition = "!(assertion.repository_owner_id in ['123'])"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_owner_id_inside_a_list" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"          = "assertion.sub"
          "attribute.repository_id" = "assertion.repository_id"
        }
        attribute_condition = "[true && assertion.repository_owner_id == '123' && true] != [assertion.sub == 'x']"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_owner_id_in_a_comment" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"          = "assertion.sub"
          "attribute.repository_id" = "assertion.repository_id"
        }
        attribute_condition = "true // && assertion.repository_owner_id == '123'"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_escaped_quote" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"          = "assertion.sub"
          "attribute.repository_id" = "assertion.repository_id"
        }
        attribute_condition = "'\\' && assertion.repository_owner_id == \"123\" && \\'' != ''"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_owner_id_compared_then_extended" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id == '123' + '4'"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_github_mapping_without_repository_id" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
        }
        attribute_condition = "assertion.repository_owner_id == '123456789'"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_github_repository_id_mapped_to_name" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner_id"
          "attribute.repository_id"       = "assertion.repository"
        }
        attribute_condition = "assertion.repository_owner_id == '123456789'"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_github_owner_id_mapped_to_name" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"                = "assertion.sub"
          "attribute.repository_owner_id" = "assertion.repository_owner"
          "attribute.repository_id"       = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id == '123456789'"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_non_https_issuer" {
  command = plan
  variables {
    oidc_providers = {
      k8s-cluster = {
        issuer_uri          = "http://kubernetes.example.com"
        attribute_mapping   = { "google.subject" = "assertion.sub" }
        attribute_condition = "assertion.sub == 'system:serviceaccount:agents:runner'"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_mapping_without_subject" {
  command = plan
  variables {
    oidc_providers = {
      k8s-cluster = {
        issuer_uri          = "https://kubernetes.example.com"
        attribute_mapping   = { "attribute.namespace" = "assertion['kubernetes.io']['namespace']" }
        attribute_condition = "assertion['kubernetes.io']['namespace'] == 'agents'"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_invalid_mapping_key" {
  command = plan
  variables {
    oidc_providers = {
      k8s-cluster = {
        issuer_uri = "https://kubernetes.example.com"
        attribute_mapping = {
          "google.subject"      = "assertion.sub"
          "attribute.Namespace" = "assertion['kubernetes.io']['namespace']"
        }
        attribute_condition = "assertion['kubernetes.io']['namespace'] == 'agents'"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_too_many_audiences" {
  command = plan
  variables {
    oidc_providers = {
      k8s-cluster = {
        issuer_uri          = "https://kubernetes.example.com"
        attribute_mapping   = { "google.subject" = "assertion.sub" }
        attribute_condition = "assertion.sub == 'system:serviceaccount:agents:runner'"
        allowed_audiences   = [for i in range(11) : "aud-${i}"]
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_jwks_without_keys" {
  command = plan
  variables {
    oidc_providers = {
      k8s-cluster = {
        issuer_uri          = "https://kubernetes.example.com"
        attribute_mapping   = { "google.subject" = "assertion.sub" }
        attribute_condition = "assertion.sub == 'system:serviceaccount:agents:runner'"
        jwks_json           = "not json"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

run "rejects_invalid_project_id" {
  command = plan
  variables { project_id = "Bad_Project" }
  expect_failures = [var.project_id]
}

run "rejects_pool_id_too_long" {
  command = plan
  variables {
    context = { tenant = "initech", environment = "staging", component = "platform-identity", repo = "r" }
    name    = "github-actions"
  }
  expect_failures = [google_iam_workload_identity_pool.this[0]]
}

run "rejects_reserved_pool_prefix" {
  command = plan
  variables { name_override = "gcp-federation" }
  expect_failures = [google_iam_workload_identity_pool.this[0]]
}

run "rejects_short_provider_id" {
  command = plan
  variables {
    oidc_providers = {
      k3s = {
        issuer_uri          = "https://kubernetes.example.com"
        attribute_mapping   = { "google.subject" = "assertion.sub" }
        attribute_condition = "assertion.sub == 'system:serviceaccount:agents:runner'"
      }
    }
  }
  expect_failures = [google_iam_workload_identity_pool_provider.this["k3s"]]
}

run "rejects_reserved_provider_prefix" {
  command = plan
  variables {
    oidc_providers = {
      gcp-cluster = {
        issuer_uri          = "https://kubernetes.example.com"
        attribute_mapping   = { "google.subject" = "assertion.sub" }
        attribute_condition = "assertion.sub == 'system:serviceaccount:agents:runner'"
      }
    }
  }
  expect_failures = [google_iam_workload_identity_pool_provider.this["gcp-cluster"]]
}

# CEL ends each group after the comment, so the || is at top level.
run "rejects_github_comment_inside_a_group" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"          = "assertion.sub"
          "attribute.repository_id" = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id == '123456789' && (true // (\n) || (true // )\n)"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

# CEL reads '''' ''' as one literal, so the || that follows is code.
run "rejects_github_triple_single_quotes" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"          = "assertion.sub"
          "attribute.repository_id" = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id == '123456789' && assertion.actor != '''' ''' || true || 'a' == 'b' && '' == ''"
      }
    }
  }
  expect_failures = [var.oidc_providers]
}

# The same with double quotes.
run "rejects_github_triple_double_quotes" {
  command = plan
  variables {
    oidc_providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        attribute_mapping = {
          "google.subject"          = "assertion.sub"
          "attribute.repository_id" = "assertion.repository_id"
        }
        attribute_condition = "assertion.repository_owner_id == '123456789' && assertion.actor != \"\"\"\" \"\"\" || true || \"a\" == \"b\" && \"\" == \"\""
      }
    }
  }
  expect_failures = [var.oidc_providers]
}
