# gcp/workload-identity-pool

A workload identity pool and its OIDC providers, so a GitHub Actions workflow or a Kubernetes
workload signs in to Google Cloud with a short-lived token and no stored key. It follows
[the module standard](../../../docs/spec/module-standard.md).

```hcl
module "wif" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/workload-identity-pool?ref=gcp-workload-identity-pool-v0.1.0" # x-release-please-version

  context    = local.context # tenant, environment, component, repo from the root
  name       = "ci"          # pool id: <tenant>-<environment>-<component>-ci
  project_id = var.project_id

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
```

## Providers

`oidc_providers` is a map keyed by provider id. The key becomes the provider's id inside the pool,
so it is stable and human-chosen (MS-2.6). One pool serves several issuers. Two common shapes:

| Issuer | `issuer_uri` | Typical mapping | Typical condition |
|---|---|---|---|
| GitHub Actions | `https://token.actions.githubusercontent.com` | `google.subject`, `attribute.repository_id` (both required) | `assertion.repository_owner_id == '<owner id>'`, optionally `&& ...` |
| Kubernetes or k3s | the cluster's service-account issuer | `google.subject`, `attribute.namespace`, `attribute.service_account` | `assertion['kubernetes.io']['namespace'] == '<namespace>'` |

A cluster whose issuer Google cannot reach (a private API server) sets `jwks_json` to the
cluster's public keys (`kubectl get --raw /openid/v1/jwks`). It is public key material, not a
secret.

## Defaults and rules

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Attribute condition | none: required and non-empty | none (invariant). A provider without a condition trusts every subject on its issuer |
| GitHub owner guard | on for the GitHub Actions issuer | none (invariant). The mapping must map `attribute.repository_id` to its claim, and the condition must have `assertion.repository_owner_id == '<numeric id>'`, or `in` a list of ids, as a top-level conjunct |
| Issuer | required | must be `https://`, with no query or fragment |
| `google.subject` mapping | required | none; the API requires it for OIDC providers |
| Allowed audiences | empty: the token audience must be the provider's own resource name | `allowed_audiences = ["..."]`, at most 10 |
| Provider state | enabled | `disabled = true` stops new token exchanges without deleting the provider |
| Pool deletion | `deletion_policy = "PREVENT"` | `deletion_protection = { enabled = false }` (sets `DELETE`) for teardown |
| Provider deletion | unprotected: removing a provider from the map deletes it | `deletion_protection = { providers = true }` where losing one by mistake would lock out CI. `disabled = true` is an immediate stop that keeps the provider |

The GitHub guard applies to `https://token.actions.githubusercontent.com` and to any enterprise
issuer under it. It pins trust to numeric ids, which survive a rename; an owner or repository name
can be released and claimed by someone else. It requires:

- `attribute.repository_id = "assertion.repository_id"` in the mapping, so IAM grants can name a
  repository by id. `attribute.repository_owner_id` is optional, and maps to
  `assertion.repository_owner_id` when present
- `assertion.repository_owner_id == '<numeric id>'` in the condition, or
  `assertion.repository_owner_id in ['<numeric id>', ...]` for several owners, as a top-level
  conjunct: joined to the rest only by `&&`
- no top-level `||` or `?:`, which could make the owner check optional; an `||` inside parentheses,
  under the owner-id conjunct, is fine
- no comment, no escaped or triple quote, and no top-level list or map other than a list of literals
- at most eight levels of parentheses

Accepted:

```text
assertion.repository_owner_id == '123456789'
assertion.repository_owner_id in ['123456789', '987654']
assertion.repository_owner_id == '123456789' && (assertion.ref == 'refs/heads/main' || assertion.ref.startsWith('refs/tags/'))
```

Rejected: `assertion.repository_owner_id != '123'`, `assertion.repository_owner_id == '123' || true`,
`(assertion.repository_owner_id == '123' || true)`, and a name such as `== 'acme'` or
`in ['123', 'acme']`.

The guard is a textual check of the expression's shape. It proves the owner-id comparison cannot be
bypassed at the top level, not that the rest of the condition is what you meant. Find the ids with
`gh api orgs/<org> --jq .id` (or `users/<user>`) and `gh api repos/<owner>/<repo> --jq .id`.

## Outputs for CI and IAM

`provider_names` gives each provider's full resource name, the value a CI sign-in step takes as
`workload_identity_provider`:

```text
projects/<project-number>/locations/global/workloadIdentityPools/<pool-id>/providers/<key>
```

`principal_sets` gives one IAM member prefix per custom attribute (`attribute.<name>`) mapped by
any provider, keyed by `<name>`. Attributes are pool-wide, so the map is the union over every
provider. Each value ends in `/`; append the attribute's value to get a member:

```text
principalSet://iam.googleapis.com/projects/<project-number>/locations/global/workloadIdentityPools/<pool-id>/attribute.<name>/
```

Grant a repository by its numeric id (`gh api repos/<owner>/<repo> --jq .id`), not its name:
`attribute.repository_id/<id>` survives a rename or transfer, while `attribute.repository/<owner>/<repo>`
would match whoever next creates a repository with that name.

```hcl
resource "google_service_account_iam_member" "deployer" {
  service_account_id = google_service_account.deployer.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "${module.wif.principal_sets["repository_id"]}987654321" # repository id
}
```

`google.*` mappings get no entry. A single subject is
`principal://iam.googleapis.com/<pool_name>/subject/<value>`.

## Cost shape

None. Workload identity pools, providers and token exchange are not billed. No input changes that.

## Adopting an existing pool

Set `name_override` to the existing pool id, key each existing provider by its current id, add
`moved` blocks from the raw resources (or `import` blocks), and require a plan with nothing to add
or destroy (ADR-0013).

```hcl
moved {
  from = google_iam_workload_identity_pool.github
  to   = module.wif.google_iam_workload_identity_pool.this[0]
}

moved {
  from = google_iam_workload_identity_pool_provider.github
  to   = module.wif.google_iam_workload_identity_pool_provider.this["github-actions"]
}
```

- Copy `display_name`, `description`, the mapping, the condition and the JWKS as they are.
- If the raw resources had `prevent_destroy`, set `deletion_protection = { providers = true }`: the
  `moved` block drops that lifecycle rule, and this replaces it. The plan then shows
  `deletion_policy` changing from `DELETE` to `PREVENT`, which lives in Terraform state only.
- An audience that is the provider's own resource name can be built from the module's `pool_name`
  output, passed back into `oidc_providers`. The pool does not depend on that input, so there is no
  cycle.

## Removing a pool

The pool is deletion-protected by default: `deletion_policy = "PREVENT"` sits in state, so a
destroy or an apply that would delete the pool fails, even after the module call is removed
(MS-5.4, ADR-0011). To tear one down, set `deletion_protection = { enabled = false }`, apply, then
destroy. A deleted pool's id stays reserved for about 30 days, and every IAM binding on its
principals stops matching, so recreating the same id fails until then.

Providers are not protected by default: removing one from the map deletes it, so revoking trust takes
one apply. With `deletion_protection = { providers = true }` it takes two: turn that off, then remove
the provider. For an immediate stop that keeps the provider and its id, set `disabled = true`; new token
exchanges are refused at the next apply.

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | Short-lived federated tokens instead of keys; a required, non-empty condition per provider; GitHub trust pinned to the immutable owner id as an unbypassable top-level conjunct; repository grants by immutable id; https issuers only | Removing a provider is unprotected by default, on purpose, so trust can be revoked in one apply |
| Reliability | `deletion_policy = "PREVENT"` on the pool, held in state | Teardown takes a tfvars change (`deletion_protection.enabled = false`) and an apply before the destroy, which review sees |
| Cost optimization | Nothing is billed | None |
| Operational excellence | Pool id from context; providers keyed by stable ids; outputs shaped for CI and IAM bindings | Pools have no labels, so the context labels are not applied |
| Performance | Token exchange is served by Google's STS; nothing to size | None |
| Sustainability | No resources run or store data | None |

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.14, < 2.0 |
| google | >= 8.3, < 9.0 |

## Providers

| Name | Version |
| ---- | ------- |
| google | >= 8.3, < 9.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| context | ../../_internal/context | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [google_iam_workload_identity_pool.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/iam_workload_identity_pool) | resource |
| [google_iam_workload_identity_pool_provider.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/iam_workload_identity_pool_provider) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| name | Logical name of this pool, unique within the component. Kebab-case. The pool id is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>; the API limits it to 4-32 characters. | `string` | n/a | yes |
| oidc_providers | OIDC providers in the pool, keyed by provider id (4-32 characters of [a-z0-9-], not starting with gcp-). Each provider takes:   issuer_uri           https URL of the token issuer   attribute_mapping    Google attribute => CEL expression; must map google.subject   attribute_condition  CEL expression every token must satisfy; required and non-empty   allowed_audiences    accepted aud values (at most 10); empty means the provider's own resource name   jwks_json            the issuer's public JWKS, for an issuer Google cannot reach (a private cluster)   disabled             stops new token exchanges without deleting the provider   display_name         name shown in the console, at most 32 characters A GitHub Actions issuer (https://token.actions.githubusercontent.com, or an enterprise issuer under it) must map attribute.repository_id to assertion.repository_id, and its condition must have assertion.repository_owner_id == '<numeric id>', or assertion.repository_owner_id in ['<numeric id>', ...] for several owners, as a top-level conjunct: no top-level \|\| or ?:, so no other clause can widen it. attribute.repository_owner_id is optional, and maps to assertion.repository_owner_id when present. Trust is then pinned to immutable numeric ids, and IAM grants name a repository as attribute.repository_id/<id>, which survives a rename. | ```map(object({ issuer_uri = string attribute_mapping = map(string) attribute_condition = string allowed_audiences = optional(list(string), []) jwks_json = optional(string) disabled = optional(bool, false) display_name = optional(string) }))``` | n/a | yes |
| project_id | Project that owns the pool. | `string` | n/a | yes |
| deletion_protection | When enabled, Terraform refuses to destroy the pool (deletion_policy PREVENT). Providers are not protected unless providers is true, so by default removing one from oidc_providers revokes its trust in one apply. Set providers = true where losing a provider by mistake would lock out CI. A provider's disabled is the immediate stop either way. | ```object({ enabled = optional(bool, true) providers = optional(bool, false) })``` | `{}` | no |
| description | What the pool is for. Null leaves it unset. At most 256 characters. | `string` | `null` | no |
| display_name | Human-readable name shown in the console. Null leaves it unset. At most 32 characters. | `string` | `null` | no |
| enabled | Set false to create nothing. Every output is then null. | `bool` | `true` | no |
| name_override | Verbatim pool id, only for adopting a pool that predates the naming convention (ADR-0013). Leave null for new pools. | `string` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| pool_id | Short pool id (the last segment of pool_name). Null when the module is disabled. |
| pool_name | Full resource name of the pool: projects/<project-number>/locations/global/workloadIdentityPools/<pool-id>. Null when the module is disabled. |
| principal_sets | IAM member prefix per custom attribute mapped by any provider, keyed by the attribute name without 'attribute.': principalSet://iam.googleapis.com/<pool_name>/attribute.<name>/. Append the attribute value to get a member: the repository_id entry followed by a repository's numeric id (gh api repos/<owner>/<repo> --jq .id) matches that one repository and survives a rename or transfer; grant by repository_id, not by the repository name. google.* mappings get no entry. |
| provider_names | Full resource name of each provider, keyed like var.oidc_providers: projects/<project-number>/locations/global/workloadIdentityPools/<pool-id>/providers/<key>. This is the value CI takes as workload_identity_provider. |
<!-- END_TF_DOCS -->
