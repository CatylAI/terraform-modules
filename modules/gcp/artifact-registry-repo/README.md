# gcp/artifact-registry-repo

One Docker-format Artifact Registry repository for container images, with bounded retention and
the bindings that let named principals pull or push. It can instead be a pull-through cache of an
upstream registry such as Docker Hub. It follows
[the module standard](../../../docs/spec/module-standard.md).

```hcl
module "orders_images" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/artifact-registry-repo?ref=gcp-artifact-registry-repo-v0.4.1" # x-release-please-version

  context    = local.context # tenant, environment, component, repo from the root
  name       = "images"      # id: <tenant>-<environment>-<component>-images
  project_id = var.project_id
  location   = var.region

  access = {
    ci      = { role = "roles/artifactregistry.writer", members = { ci = module.ci_sa.member } }
    runtime = { role = "roles/artifactregistry.reader", members = { nodes = module.nodes_sa.member } }
  }
}
```

Tag images as `${module.orders_images.registry_uri}/<image>:<tag>`.

## Prerequisites

Enable these APIs in the project, in its root (for example through `gcp/project-services`):

- `artifactregistry.googleapis.com`
- `containerscanning.googleapis.com`, for vulnerability scanning to run. The repository inherits
  the project's scanning setting by default, so without this API nothing is scanned.

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Format | Docker, standard repository | `remote = { enabled = true, preset = "docker-hub" }` for a pull-through cache (below). Other formats and virtual repositories are out of scope until a consumer needs them (MS-1.5) |
| Tags | immutable | `immutable_tags = false` |
| Untagged images | deleted after 7 days | `cleanup = { untagged_older_than_days = 3 }` |
| Tagged images | deleted after 180 days, only when `immutable_tags = false`; with immutable tags they are kept (see Cost shape) | `cleanup = { tagged_older_than_days = 90 }`, or `delete_old_tagged = false` to keep them forever |
| Newest versions | the 10 newest versions of each image are always kept | `cleanup = { keep_most_recent = 25 }`. `0` drops the rule, and is accepted only with `delete_old_tagged = false` |
| Cleanup | on, deleting for real | `cleanup = { dry_run = true }` to report only, `enabled = false` to turn it off |
| Vulnerability scanning | `INHERITED`: images are scanned on push once the project enables `containerscanning.googleapis.com` | `vulnerability_scanning = { enabled = false }` to opt this repository out (`DISABLED`); `{ managed = false }` to leave the live setting alone |
| Encryption | Google-managed | `encryption = { kms_key_name = "projects/.../cryptoKeys/..." }`, a key in the repository's location. It cannot change after creation |
| Access | nobody | `access = { <name> = { role, members } }`. `role` is `roles/artifactregistry.reader` or `roles/artifactregistry.writer`. Basic roles, `allUsers` and `allAuthenticatedUsers` are rejected |
| Deletion | `deletion_policy = "PREVENT"` | `deletion_protection = { enabled = false }` for scratch environments |

Cleanup policies act together: a KEEP policy wins over every DELETE policy, so the newest
`keep_most_recent` versions of each image survive whatever the age rules match. Keep that count
above the number of image versions running at once, including rollback targets.

Every binding is additive: one IAM member per grant, never an authoritative policy or binding.

A public repository is not offered. It would be an MS-5.3 opening, and no consumer needs one yet.

## Pull-through cache

```hcl
module "docker_hub" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/artifact-registry-repo?ref=gcp-artifact-registry-repo-v0.4.1" # x-release-please-version

  context    = local.context
  name       = "docker-hub"
  project_id = var.project_id
  location   = var.region

  remote = { enabled = true, preset = "docker-hub" }
  access = { runners = { role = "roles/artifactregistry.reader", members = { ci = module.runner_sa.member } } }
}
```

Pull `${module.docker_hub.registry_uri}/library/debian:bookworm-slim` in place of
`debian:bookworm-slim`. The first pull fetches and keeps a copy, so later pulls survive an upstream
outage and don't count against its rate limit. Use `uri` for a registry without a preset.

- **Credentials.** Without `credentials` the upstream is read anonymously, under its anonymous rate
  limit. With them, create the secret and grant the project's Artifact Registry service agent
  (`service-<project number>@gcp-sa-artifactregistry.iam.gserviceaccount.com`)
  `roles/secretmanager.secretAccessor` on it first.
- **Cleanup** applies to cached copies too. A deleted copy is fetched again on its next pull.
- **Choose at creation.** Switching a repository between standard and remote replaces it, which
  deletion protection refuses.

## Naming

The id is `<prefix>-<name>`, where the prefix is `context.name_prefix` or
`<tenant>-<environment>-<component>`. Artifact Registry allows at most 63 characters of lowercase
letters, digits and hyphens, starting with a letter and not ending with a hyphen. A precondition
fails the plan otherwise. `name_override` is for adopting an existing repository only (below).

## Cost shape

Billed per GB stored per month, plus network egress when images leave the location (pulls from
another region or the internet). Cleanup bounds storage. A multi-region location costs more per GB
than a region, and pulls from inside that multi-region are free. Vulnerability scanning is billed
per image scanned, under Artifact Analysis pricing, once the project enables the API.

With `immutable_tags = true` (the default), the `delete-old-tagged` rule deletes nothing: Artifact
Registry never deletes a tagged artifact in a repository with immutable tags. Tagged images are kept
forever in that case, and only untagged images are bounded by cleanup. Tagged storage then grows
with every release, so set `immutable_tags = false` if the age rule on tagged images must apply.

## Adopting an existing repository

Set `name_override` to the existing id, add a `moved` block (from a raw resource) or an `import`
block, and require a plan that changes nothing but the labels and `deletion_policy`, which lives only
in state (ADR-0013). State the live retention exactly; tightening it is a change of its own, first
with `dry_run = true` to read what the policies would delete. For a repository that deletes only
untagged images and never set scanning:

```hcl
cleanup                = { untagged_older_than_days = 30, delete_old_tagged = false, keep_most_recent = 0 }
vulnerability_scanning = { managed = false }
```

The untagged rule must have the policy id `delete-untagged`. A policy with another id shows as
replaced in the plan, which changes its name and nothing else.

```hcl
moved {
  from = google_artifact_registry_repository.orders
  to   = module.orders_images.google_artifact_registry_repository.this[0]
}
```

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | Immutable tags, so a deployed tag cannot be repointed; vulnerability scanning on push, inherited from the project; nobody can pull or push until an explicit `access` entry says so; no public access; roles limited to reader and writer | Repository administration needs a direct IAM grant in the root; scanning needs the API enabled in the root |
| Reliability | `deletion_policy = "PREVENT"`; the newest 10 versions of each image are never cleaned up | Teardown takes a tfvars change first |
| Cost optimization | Untagged images go after 7 days and, with mutable tags, tagged ones after 180, so storage stays bounded (MS-14.3) | Immutable tags (the default) stop the tagged-image rule, so tagged storage is unbounded; with mutable tags, an image older than 180 days and outside the newest 10 is deleted, so raise `keep_most_recent` or set `delete_old_tagged = false` for long-lived pins. Scanning bills per image |
| Operational excellence | Id and labels derived from context; `dry_run` previews cleanup | None |
| Performance | Pulls from inside the location are fastest; choose the location where the images run | A multi-region location trades a little latency for availability |
| Sustainability | Cleanup removes images nobody can deploy | None |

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
| [google_artifact_registry_repository.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/artifact_registry_repository) | resource |
| [google_artifact_registry_repository_iam_member.access](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/artifact_registry_repository_iam_member) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| location | Region (e.g. us-east1) or multi-region (us, europe, asia) of the repository. Images are pulled from <location>-docker.pkg.dev. | `string` | n/a | yes |
| name | Logical name of this repository, unique within the component. Kebab-case. The repository id is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>; it must come to at most 63 characters. | `string` | n/a | yes |
| project_id | Project that owns the repository. | `string` | n/a | yes |
| access | Principals granted pull or push on this repository, keyed by a stable binding name. role is roles/artifactregistry.reader (pull) or roles/artifactregistry.writer (pull and push). Members are a map keyed by a stable member name, so a principal created in the same apply can be granted; each is an additive binding. Nobody is granted anything by default. Public principals are rejected. | ```map(object({ role = string members = map(string) }))``` | `{}` | no |
| cleanup | Bounded retention (MS-14.3). Untagged images older than untagged_older_than_days are deleted. When delete_old_tagged is true, tagged images older than tagged_older_than_days are deleted, except the keep_most_recent newest versions of each image, which are always kept. delete_old_tagged = false keeps tagged images forever, and only then may keep_most_recent be 0, which leaves the keep policy out: old untagged images are then deleted however new they are. With immutable_tags = true, Artifact Registry never deletes a tagged image, so the tagged-image rule deletes nothing. dry_run = true reports what would be deleted and deletes nothing. enabled = false turns cleanup off. | ```object({ enabled = optional(bool, true) dry_run = optional(bool, false) untagged_older_than_days = optional(number, 7) delete_old_tagged = optional(bool, true) tagged_older_than_days = optional(number, 180) keep_most_recent = optional(number, 10) })``` | `{}` | no |
| deletion_protection | When enabled, Terraform refuses to destroy the repository (deletion_policy PREVENT). Destroying a repository deletes every image in it. | ```object({ enabled = optional(bool, true) })``` | `{}` | no |
| description | What the repository holds. Null leaves it unset. | `string` | `null` | no |
| enabled | Set false to create nothing. Every output is then null. | `bool` | `true` | no |
| encryption | Customer-managed encryption. Null kms_key_name uses Google-managed keys. The key must be in the repository's location. It cannot change after creation. | ```object({ kms_key_name = optional(string) })``` | `{}` | no |
| immutable_tags | When true, a pushed tag cannot be moved to a different image, so a deployed tag always means the same bytes. Ignored when remote.enabled: a cache's tags follow its upstream. | `bool` | `true` | no |
| name_override | Verbatim repository id, only for adopting a repository that predates the naming convention (ADR-0013). Leave null for new repositories. | `string` | `null` | no |
| remote | Makes this repository a pull-through cache of one upstream registry instead of a repository you push to. The first pull of an image fetches it from the upstream and keeps a copy; later pulls use the copy. preset names a public registry (docker-hub); uri points at any other registry, e.g. https://ghcr.io. Set exactly one. credentials authenticate to the upstream: password_secret_version is a Secret Manager reference (projects/<p>/secrets/<s>/versions/<v>), and the project's Artifact Registry service agent needs roles/secretmanager.secretAccessor on it. A repository cannot change between standard and remote after creation: Terraform replaces it. immutable_tags does not apply to a cache. | ```object({ enabled = optional(bool, false) preset = optional(string) uri = optional(string) credentials = optional(object({ username = string password_secret_version = string })) })``` | `{}` | no |
| vulnerability_scanning | Automatic vulnerability scanning of images pushed to this repository. Enabled (INHERITED) by default: the repository follows the project's scanning setting, so images are scanned once the root enables containerscanning.googleapis.com. enabled = false opts this repository out (DISABLED) even when the project scans. managed = false leaves the live setting alone, for adopting a repository that never set one; such a repository follows the project too. | ```object({ enabled = optional(bool, true) managed = optional(bool, true) })``` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| id | Full resource name of the repository, projects/<project>/locations/<location>/repositories/<id>. Null when the module is disabled. |
| registry_uri | Image reference prefix, <location>-docker.pkg.dev/<project>/<id>. Append /<image>:<tag>. Null when the module is disabled. |
| repository_id | Short id of the repository. Null when the module is disabled. |
<!-- END_TF_DOCS -->
