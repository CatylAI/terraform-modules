# gcp/secret

One Secret Manager container and the bindings that let named principals read or write it. It never
creates a version, so no secret value ever enters plan or state (ADR-0006). It follows
[the module standard](../../../docs/spec/module-standard.md).

```hcl
module "orders_db_dsn" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/secret?ref=gcp-secret-v0.1.0"

  context    = local.context # tenant, environment, component, repo from the root
  name       = "db-dsn"      # id: <tenant>-<environment>-<component>-db-dsn
  project_id = var.project_id

  access = {
    runtime = {
      role    = "roles/secretmanager.secretAccessor"
      members = { api = module.orders_api_sa.member }
    }
  }
}
```

Hand `module.orders_db_dsn.id` (`projects/<p>/secrets/<s>`) to whatever reads the secret. Seed
the value outside Terraform, for example with `gcloud secrets versions add`.

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Versions | never created | none (invariant, ADR-0006). Seed values outside Terraform |
| Replication | automatic | `replication = { locations = { us-east1 = {}, us-west1 = {} } }` pins the payload to those regions. It cannot change after creation |
| Encryption | Google-managed | `encryption = { kms_key_name = "projects/.../cryptoKeys/..." }` for automatic replication, or a `kms_key_name` per location when locations are pinned |
| Access | nobody | `access = { <name> = { role, members } }`. `role` is one of `roles/secretmanager.secretAccessor`, `roles/secretmanager.viewer`, `roles/secretmanager.secretVersionAdder` or `roles/secretmanager.secretVersionManager`. Basic roles, `allUsers` and `allAuthenticatedUsers` are rejected |
| Version destruction | delayed one day (`86400s`); the version is disabled and restorable meanwhile | `version_destroy_ttl = "604800s"` for longer, `null` to destroy at once |
| Deletion | `deletion_policy = "PREVENT"` | `deletion_protection = { enabled = false }` for scratch environments |

Every binding is additive: one IAM member per grant, never an authoritative policy or binding. The
module adds what it is given and never removes a grant it did not create.

`role` in `access` has no default. An entry names the right it grants, so a reader of the payload
is always visible in the root's tfvars.

## Naming

The id is `<prefix>-<name>`, where the prefix is `context.name_prefix` or
`<tenant>-<environment>-<component>`. Secret Manager allows 1-255 characters of letters, digits,
`-` and `_`; a precondition fails the plan otherwise. `name_override` is for adopting an existing
container only (below).

## Cost shape

Billed per active version per month and per access operation. The module creates no version, so a
container alone costs nothing until a value is seeded. Each pinned replication location bills its
versions again, so `replication.locations` multiplies the version cost by the number of regions.

## Adopting an existing container

Set `name_override` to the existing id, add a `moved` block (from a raw resource) or an `import`
block, and require a plan that shows no changes (ADR-0013). Match `replication` to the container's
current policy first, because a replication change forces replacement.

```hcl
moved {
  from = google_secret_manager_secret.orders_dsn
  to   = module.orders_db_dsn.google_secret_manager_secret.this[0]
}
```

Existing versions are left alone: the module manages the container, not its values.

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | No value in state, ever; nobody can read the payload until an explicit `access` entry says so; roles limited to four Secret Manager roles; no public principals | A role outside the four needs a direct IAM grant in the root |
| Reliability | `deletion_policy = "PREVENT"`; destroyed versions stay restorable for a day; automatic replication across regions | Teardown takes a tfvars change first |
| Cost optimization | Automatic replication bills each version once; no version is created by the module | Pinned locations multiply version cost by the number of regions |
| Operational excellence | Id and labels derived from context; one input shape across modules | Seeding and rotating values is a separate step outside Terraform |
| Performance | Not applicable; Secret Manager has no capacity settings | None |
| Sustainability | A container holds no data until a value is seeded | None |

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
| [google_secret_manager_secret.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/secret_manager_secret) | resource |
| [google_secret_manager_secret_iam_member.access](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/secret_manager_secret_iam_member) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| name | Logical name of this Secret Manager container, unique within the component. Kebab-case. The id is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>. | `string` | n/a | yes |
| project_id | Project that owns the container. | `string` | n/a | yes |
| access | Principals granted a Secret Manager role on this container, keyed by a stable binding name. role is one of roles/secretmanager.secretAccessor (read the payload), roles/secretmanager.viewer (metadata only), roles/secretmanager.secretVersionAdder (add versions) or roles/secretmanager.secretVersionManager (add and manage versions). Members are a map keyed by a stable member name, so a principal created in the same apply can be granted; each is an additive binding. Nobody is granted anything by default. Public principals are rejected. | ```map(object({ role = string members = map(string) }))``` | `{}` | no |
| deletion_protection | When enabled, Terraform refuses to destroy the container (deletion_policy PREVENT). Destroying a container destroys every version in it. | ```object({ enabled = optional(bool, true) })``` | `{}` | no |
| enabled | Set false to create nothing. Every output is then null. | `bool` | `true` | no |
| encryption | Customer-managed encryption for automatic replication. Null kms_key_name uses Google-managed keys. With pinned locations, set each location's kms_key_name in replication instead. | ```object({ kms_key_name = optional(string) })``` | `{}` | no |
| name_override | Verbatim id, only for adopting a container that predates the naming convention (ADR-0013). Leave null for new containers. | `string` | `null` | no |
| replication | Where the payload is stored. An empty locations map (the default) replicates automatically. A non-empty map pins the payload to those regions, keyed by region (e.g. us-east1), each with an optional customer-managed key in that region. Replication cannot change after creation. | ```object({ locations = optional(map(object({ kms_key_name = optional(string) })), {}) })``` | `{}` | no |
| version_destroy_ttl | Delay between a request to destroy a version and its destruction, as seconds with an 's' suffix. During the delay the version is disabled and can be restored. Default one day. Null destroys versions at once. | `string` | `"86400s"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| id | Secret Manager reference to the container, projects/<project>/secrets/<id>, the form other modules accept for a secret (MS-6.2). Null when the module is disabled. |
| secret_id | Short id of the container within its project. Null when the module is disabled. |
<!-- END_TF_DOCS -->
