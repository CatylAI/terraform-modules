# gcp/cloud-run-service

One Cloud Run service: a container from an image you supply, internal-only and scaled to zero by
default, with probes, plain and Secret Manager environment variables, and explicit invokers. It
follows [the module standard](../../../docs/spec/module-standard.md).

By default the deploy pipeline owns the running image: `image` seeds the first revision, and later
image changes come from `gcloud run deploy`, which the module leaves alone
([ADR-0019](../../../docs/adr/0019-pipeline-owns-cloud-run-image.md)). A root that deploys the image
itself sets `image_owner = "terraform"` ([below](#who-owns-the-image)).

```hcl
module "api" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/cloud-run-service?ref=gcp-cloud-run-service-v0.4.0" # x-release-please-version

  context         = local.context # tenant, environment, component, repo from the root
  name            = "api"         # service: <tenant>-<environment>-<component>-api
  project_id      = var.project_id
  region          = var.region
  image           = var.image     # from the deploy pipeline, pinned by digest
  service_account = module.api_sa.email

  env        = { LOG_LEVEL = "info" }
  secret_env = { DATABASE_URL = { secret = module.db_dsn.secret_id } }
  invokers   = { frontend = module.frontend_sa.member }
}
```

## Prerequisites

Enable these APIs in the project, in its root (for example through `gcp/project-services`):

- `run.googleapis.com`
- `binaryauthorization.googleapis.com`, because Binary Authorization enforcement is on by default
  (below). Enable it in the same change that adopts this version.

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Image | none: required for the first revision | `image`, a full reference with tag or digest; ignored after creation (ADR-0019) |
| Image owner | the deploy pipeline | `image_owner = "terraform"` when a change to `image` is the deploy (ADR-0035) |
| Description | none | `description` |
| Identity | `service_account` (required) | none; never the Compute Engine default account |
| Command and arguments | the image's own | `command` and `args` |
| Ingress | internal traffic and Google Cloud load balancers | `ingress = { internal_only = true }` to drop the load balancers; `ingress = { public = { enabled = true, justification = "..." } }` (MS-5.3) |
| Invokers | nobody | `invokers = { <name> = <member> }`; `unauthenticated = { enabled = true, justification = "..." }` for an endpoint that authenticates requests itself (MS-5.3) |
| Scaling | 0 to 10 instances, 80 requests each (MS-14.2) | `scaling = { min_instances, max_instances, concurrency }` |
| Resources | 1 CPU, 512Mi, CPU billed only during requests, startup boost | `resources` |
| Probes | startup on `/health?deep=true`, liveness on `/health` | `probes = { path, path_deep }`; `probes = { startup = { type = "tcp" } }` to check only the port, or `"none"` to leave the live probe alone |
| Environment | none | `env` (plain) and `secret_env` (Secret Manager references, read at start) |
| Mounted files | none | `secret_files = { config = { secret, directory, file } }` (Secret Manager, read-only) |
| Revision labels | the same as the service's | `revision_labels`, to adopt a service without a new revision |
| Session affinity | off | `session_affinity = true` |
| Sandboxes | off | `sandboxes = { enabled = true }` (Google Preview, below) |
| Network | no VPC access | `vpc_access = { network, subnetwork, egress }` for private Cloud SQL or internal services |
| Request timeout | 60 seconds | `request_timeout_seconds` (1 to 3600) |
| Runtime | gen2 execution environment | `execution_environment = "EXECUTION_ENVIRONMENT_GEN1"`; `null` leaves the choice to Cloud Run |
| Encryption | Google-managed | `encryption = { kms_key_name = "projects/.../cryptoKeys/..." }` |
| Binary Authorization | enforced, against the project's default policy (MS-5.6) | `binary_authorization = { policy = "projects/<p>/platforms/cloudRun/<policy>" }` for a named platform policy; `binary_authorization = { enabled = false }` to stop enforcing |
| Deletion | protected | `deletion_protection = { enabled = false }` for scratch environments |

## Who owns the image

| `image_owner` | A new image ships through | Terraform, on `image` |
|---|---|---|
| `"pipeline"` (default) | `gcloud run deploy` in the deploy workflow | creates the service with it, then ignores it |
| `"terraform"` | a changed `image`, then `terraform apply` | deploys it, and reverts an image anyone else deployed |

Use `"terraform"` when the tag is committed in code (by a person or a bot) or computed there (a hash
of the source). Never let both deploy: each would undo the other.

Terraform cannot switch `ignore_changes` on an input, so each owner has its own resource address
([ADR-0035](../../../docs/adr/0035-choose-the-cloud-run-image-owner.md)). To change the owner of a
service that exists, move it in the same change. Without the block the plan destroys the service and
creates it again:

```hcl
moved {
  from = module.api.google_cloud_run_v2_service.this[0]
  to   = module.api.google_cloud_run_v2_service.terraform_image[0]
}
```

## Openings

A public service is two decisions, each with its own justification: `ingress.public` lets internet
traffic reach the service, and `unauthenticated` drops the identity-token check. A webhook receiver
needs both and must authenticate each request itself (for GitHub, the HMAC signature). An internal
service that other identities call needs neither: list them in `invokers`.

An internal service whose clients can only send its own token, such as an LLM gateway with virtual
keys, uses `ingress.internal_only` with `unauthenticated`
([ADR-0025](../../../docs/adr/0025-unauthenticated-on-internal-only-ingress.md)). With the default
ingress, `unauthenticated` fails the plan.

## Sandboxes

`sandboxes = { enabled = true }` lets the container start
[Cloud Run sandboxes](https://docs.cloud.google.com/run/docs/configuring/services/sandboxes) to run
untrusted code. The feature is in Preview, so the module sets the service's launch stage to `BETA`.
Sandboxes share the instance's CPU and memory with the service: size `resources` for both, and keep
`scaling.concurrency` low enough that the sandboxes of concurrent requests fit. Give a service that
launches sandboxes its own service account with as few roles as possible.

## Binary Authorization

The service enforces the project's Binary Authorization policy by default
([ADR-0022](../../../docs/adr/0022-binary-authorization-by-default.md)). The module turns enforcement
on; it never ships a policy, because the policy is the project's and is managed in the project's
root. A new project's default policy allows every image, so enforcement changes nothing until the
root tightens it, for example to require an attestation from the build pipeline. From then on every
service already obeys it, including revisions the pipeline deploys with `gcloud run deploy`.

## Using it with other modules

- **gcp/secret:** pass `secret_id` in `secret_env`, and grant this service's account
  `roles/secretmanager.secretAccessor` through that module's `access`.
- **gcp/artifact-registry-repo:** the image comes from its `registry_uri`; grant the Cloud Run service
  agent read access there when the registry is in another project.
- **gcp/vpc-network:** pass its network and a subnet in `vpc_access` to reach private Cloud SQL.
- **gcp/pubsub-topic:** grant this service's account publish rights through the topic's `publishers`.

## Naming

The service is `<prefix>-<name>`, where the prefix is `context.name_prefix` or
`<tenant>-<environment>-<component>`, capped at 49 characters by a precondition.

## Cost shape

Billed per vCPU-second and GiB-second while instances serve requests (with `cpu_idle`), plus a
per-request fee; scaled to zero, an idle service costs nothing. `min_instances` above zero bills
those instances all the time at the idle rate. Egress through `vpc_access` bills as VPC traffic.
Binary Authorization enforcement adds no resource here. Any charge for it, and for the Cloud KMS
signing keys an attestation policy uses, falls on the project under Google's own pricing for those
services, not on this input.

## Adopting an existing service

Set `name_override` to the service name and require a plan that changes nothing but the service's
labels (ADR-0013). Move a service that is already in the root's state; import one that is not. Each
invoker binding moves or imports the same way, to `google_cloud_run_v2_service_iam_member.invoker`.

```hcl
moved {
  from = google_cloud_run_v2_service.api
  to   = module.api.google_cloud_run_v2_service.this[0] # terraform_image[0] with image_owner = "terraform"
}

import {
  to = module.api.google_cloud_run_v2_service.this[0]
  id = "projects/acme-prod/locations/us-east1/services/legacy-api"
}
```

Any change under `template` rolls out a new revision. These inputs keep a live revision as it is,
where the module's default would change it:

| Live service | Input |
|---|---|
| never set a startup probe | `probes = { startup = { type = "none" }, liveness = { enabled = false } }` |
| no labels on its revisions, or others than the service's | `revision_labels = {}`, or the live map |
| never set an execution environment | `execution_environment = null` |
| never set a timeout | `request_timeout_seconds = 300`, Cloud Run's default |
| never set CPU boost | `resources = { startup_cpu_boost = false }` |
| does not enforce Binary Authorization | `binary_authorization = { enabled = false }`, then turn it on as a change of its own |

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | Internal ingress, no invokers, dedicated identity, secrets by reference, openings need justifications; Binary Authorization enforces the project's image policy | Every caller is a deliberate grant; once the project policy requires attestations, an unattested image cannot be deployed without breakglass |
| Reliability | Startup probe waits for dependencies; liveness restarts a hung instance; deletion protection | Cold starts at zero instances |
| Cost optimization | Scales to zero; CPU billed only during requests; bounded max instances | Latency on the first request after idle |
| Operational excellence | Names and labels from context; one image input, owned by the pipeline or by Terraform | Traffic splits are the pipeline's job |
| Performance | Startup CPU boost; concurrency 80 | Tune concurrency per workload |
| Sustainability | Nothing runs while idle | None |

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
| [google_cloud_run_v2_service.terraform_image](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/cloud_run_v2_service) | resource |
| [google_cloud_run_v2_service.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/cloud_run_v2_service) | resource |
| [google_cloud_run_v2_service_iam_member.invoker](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/cloud_run_v2_service_iam_member) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| image | Image the service is created with, pinned by digest (<registry>/<repo>/<image>@sha256:<digest>) or by tag. By default the deploy pipeline owns the image after that (gcloud run deploy) and changes here are ignored (ADR-0019); with image_owner = terraform, a change here is a rollout. | `string` | n/a | yes |
| name | Logical name of this service, unique within the component. Kebab-case. The service is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>. | `string` | n/a | yes |
| project_id | Project that runs the service. | `string` | n/a | yes |
| region | Region the service runs in, e.g. us-east1. | `string` | n/a | yes |
| service_account | Email of the service account the service runs as. Use a dedicated account with only the roles the service needs; without it, Cloud Run uses the Compute Engine default account, which usually holds Editor. | `string` | n/a | yes |
| args | Arguments to the entrypoint, replacing the image's CMD. Empty: the image's own. Never put secret values here: use secret_env or secret_files. | `list(string)` | `[]` | no |
| binary_authorization | Binary Authorization enforcement (module-standard MS-5.6, ADR-0022). Enabled by default: Cloud Run admits a revision only if its image satisfies the project's default policy, or the named Cloud Run platform policy when policy is set (projects/<p>/platforms/cloudRun/<policy>). The policy belongs to the project's root; a new project's default policy allows every image, so enabling this changes nothing until the root tightens it. Needs binaryauthorization.googleapis.com enabled in the project. enabled = false turns enforcement off. | ```object({ enabled = optional(bool, true) policy = optional(string) })``` | `{}` | no |
| command | Entrypoint, replacing the image's ENTRYPOINT. Empty: the image's own. | `list(string)` | `[]` | no |
| custom_audiences | Extra audiences an identity token may carry besides the service URL, e.g. a stable audience for Pub/Sub push that survives a URL change. Empty: the service URL only. | `list(string)` | `[]` | no |
| deletion_protection | When enabled, Terraform refuses to destroy the service. | ```object({ enabled = optional(bool, true) })``` | `{}` | no |
| description | What the service does, shown in the console. At most 512 characters. Null leaves it unset. | `string` | `null` | no |
| enabled | Set false to create nothing. Every output is then null or empty. | `bool` | `true` | no |
| encryption | Customer-managed encryption of the container image at rest: a Cloud KMS key in the service's region. Null uses Google-managed keys. | ```object({ kms_key_name = optional(string) })``` | `{}` | no |
| env | Plain environment variables, by name. Never put secret values here: use secret_env. | `map(string)` | `{}` | no |
| execution_environment | Cloud Run execution environment. Gen2 (default) gives full Linux compatibility and faster CPU and network; null leaves the choice to Cloud Run, for adopting a service that never set it. | `string` | `"EXECUTION_ENVIRONMENT_GEN2"` | no |
| image_owner | Who changes the running image. pipeline (default): the deploy workflow does, with gcloud run deploy, and Terraform ignores it after creation (ADR-0019). terraform: image is the running image, so changing it here deploys a revision, for a root whose image tag is committed or computed in code (ADR-0035). Changing the owner of an existing service moves it to another resource address: add the moved block from the README, or the plan destroys the service and creates it again. | `string` | `"pipeline"` | no |
| ingress | Where requests may come from. Default: internal traffic and Google Cloud load balancers only. internal_only drops the load balancers too, for a service only the project's own workloads call. public opens the service to the internet: an MS-5.3 opening, so enabled = true requires a justification of at least 20 characters. | ```object({ public = optional(object({ enabled = optional(bool, false) justification = optional(string) }), {}) internal_only = optional(bool, false) })``` | `{}` | no |
| invokers | Principals granted roles/run.invoker, keyed by a stable name (MS-2.6), so a principal created in the same apply can be granted. allUsers is rejected here: use unauthenticated. | `map(string)` | `{}` | no |
| name_override | Verbatim service name, only for adopting a service that predates the naming convention (ADR-0013). Leave null for new services. | `string` | `null` | no |
| port | Port the container listens on; Cloud Run passes it as PORT. | `number` | `8080` | no |
| probes | Health checks. Startup waits for path_deep (dependencies reachable) before the instance takes traffic; liveness polls path and restarts an instance that stops answering. Both are on by default (12-factor IX); timings are per probe. startup.type is http (default), tcp (only that the port accepts connections; path_deep is unused) or none (the module sets no startup probe). none is for adopting a service that never set one: Cloud Run then runs its own TCP check, and Terraform leaves whatever probe the service already has. To replace an HTTP probe with Cloud Run's own check, use tcp with period_seconds = 240, timeout_seconds = 240, failure_threshold = 1. | ```object({ path = optional(string, "/health") path_deep = optional(string, "/health?deep = true") startup = optional(object({ type = optional(string, "http") period_seconds = optional(number, 5) timeout_seconds = optional(number, 3) failure_threshold = optional(number, 24) }), {}) liveness = optional(object({ enabled = optional(bool, true) period_seconds = optional(number, 30) timeout_seconds = optional(number, 5) failure_threshold = optional(number, 3) }), {}) })``` | `{}` | no |
| request_timeout_seconds | Longest a request may run, 1 to 3600 seconds. | `number` | `60` | no |
| resources | Per-instance CPU and memory limits. cpu_idle true bills CPU only while a request is in flight; startup_cpu_boost adds CPU while an instance starts. | ```object({ cpu = optional(string, "1") memory = optional(string, "512Mi") cpu_idle = optional(bool, true) startup_cpu_boost = optional(bool, true) })``` | `{}` | no |
| revision_labels | Labels on the revision template, apart from the service's own. Null (default): the module's standard labels. A map replaces them exactly, and {} sets none: for adopting a service without a new revision, because any change to the template, labels included, rolls one out (ADR-0035). The service itself always carries the standard labels. | `map(string)` | `null` | no |
| sandboxes | Let the container launch Cloud Run sandboxes: isolated environments inside the instance for running untrusted code. A Google Preview feature, so enabling it sets the service's launch stage to BETA. Sandboxes share the instance's CPU and memory: size resources for the service plus every sandbox running at once, and lower scaling.concurrency to match. Needs the gen2 execution environment. | ```object({ enabled = optional(bool, false) })``` | `{}` | no |
| scaling | Instance scaling. min_instances defaults to 0 (MS-14.2): nothing runs, or bills, while idle, at the cost of a cold start. max_instances bounds spend; concurrency is requests per instance. | ```object({ min_instances = optional(number, 0) max_instances = optional(number, 10) concurrency = optional(number, 80) })``` | `{}` | no |
| secret_env | Environment variables, each a Secret Manager reference read at instance start, by name: secret is the secret's ID or id (gcp/secret's secret_id output), version a version number or latest. The service account needs roles/secretmanager.secretAccessor on each secret (gcp/secret's access input). | ```map(object({ secret = string version = optional(string, "latest") }))``` | `{}` | no |
| secret_files | Files mounted read-only, each from a Secret Manager reference, keyed by a volume name: secret as in secret_env, directory the absolute path to mount at, file the file's name in it. This is also how Cloud Run mounts a config file that isn't secret. The mount hides whatever the image has at directory. A program that reads its file only at start keeps the old content until a new revision rolls out, even with version latest. | ```map(object({ secret = string version = optional(string, "latest") directory = string file = string }))``` | `{}` | no |
| session_affinity | Send a client's requests to the same instance while it lives. Best effort: an instance can still go away, so keep durable state elsewhere. | `bool` | `false` | no |
| unauthenticated | Let anyone invoke the service without an identity token, for a service that authenticates requests itself (a webhook that verifies a signature, a site backend called from the browser, an internal gateway with its own keys). Turns the service's invoker IAM check off (invoker_iam_disabled) rather than granting allUsers, which domain-restricted sharing forbids (ADR-0020). An MS-5.3 opening: enabled = true requires a justification of at least 20 characters, and needs ingress.public or ingress.internal_only (ADR-0025). | ```object({ enabled = optional(bool, false) justification = optional(string) })``` | `{}` | no |
| vpc_access | Direct VPC egress: route the service's outbound traffic to private ranges (or all traffic) through a subnet, to reach private Cloud SQL or internal services. Null: no VPC access. | ```object({ network = string subnetwork = string egress = optional(string, "PRIVATE_RANGES_ONLY") })``` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| id | Service id, projects/<project>/locations/<region>/services/<name>. Null when the module is disabled. |
| name | Service name. Null when the module is disabled. |
| service_account | Email of the identity the service runs as, for granting it access elsewhere. Null when the module is disabled. |
| uri | The service's https URL, with its Google-managed certificate. Null when the module is disabled. |
<!-- END_TF_DOCS -->
