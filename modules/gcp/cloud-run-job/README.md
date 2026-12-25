# gcp/cloud-run-job

One Cloud Run job: a container that runs to completion, started by a pipeline, by a person with
`gcloud`, or on a schedule. Use it for imports, migrations and clean-up, the one-off and periodic
work that should not run by hand (MS-12, factor XII). It follows
[the module standard](../../../docs/spec/module-standard.md).

The deploy pipeline owns the image, as it does for `gcp/cloud-run-service`: `image` creates the job,
and later image changes come from `gcloud run jobs update --image`
([ADR-0019](../../../docs/adr/0019-pipeline-owns-cloud-run-image.md)).

```hcl
module "ingest" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/cloud-run-job?ref=gcp-cloud-run-job-v0.1.0"

  context         = local.context # tenant, environment, component, repo from the root
  name            = "ingest"      # job: <tenant>-<environment>-<component>-ingest
  project_id      = var.project_id
  region          = var.region
  image           = var.image
  service_account = module.ingest_sa.email

  secret_env = { DATABASE_URL = { secret = "orders-db-dsn" } }
  schedule   = { cron = "0 3 * * *", service_account = module.scheduler_sa.email }
}
```

Start it by hand with
`gcloud run jobs execute <name> --region <region> --wait`.

## Prerequisites

Enable these APIs in the project, in its root (for example through `gcp/project-services`):

- `run.googleapis.com`
- `binaryauthorization.googleapis.com`, because Binary Authorization enforcement is on by default
- `cloudscheduler.googleapis.com`, when `schedule` is set

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Image | none: required to create the job | `image`, a full reference with tag or digest; ignored after creation (ADR-0019) |
| Identity | `service_account` (required) | none; never the Compute Engine default account |
| Who can start it | nobody | `invokers = { <name> = <member> }` |
| Schedule | none | `schedule = { cron, service_account, time_zone, paused, retry_count }` |
| Execution | 1 task, 1 retry, 10 minutes | `tasks = { count, parallelism, max_retries, timeout_seconds }` |
| Resources | 1 CPU, 512Mi per task | `resources` |
| Command and arguments | the image's own | `command` and `args` |
| Environment | none | `env` (plain) and `secret_env` (Secret Manager references) |
| Mounted files | none | `secret_files = { config = { secret, directory, file } }` (Secret Manager, read-only) |
| Network | no VPC access | `vpc_access = { network, subnetwork, egress }` |
| Encryption | Google-managed | `encryption = { kms_key_name = "projects/.../cryptoKeys/..." }` |
| Binary Authorization | enforced, against the project's default policy (MS-5.6) | `binary_authorization = { policy = "..." }`, or `{ enabled = false }` to stop enforcing |
| Deletion | protected | `deletion_protection = { enabled = false }` |

## Schedules and retries

Cloud Scheduler starts the job through the Cloud Run API as `schedule.service_account`, which the
module lets start this job and nothing else. Give the schedule its own account, separate from the
one the job runs as. Two retries exist and mean different things:

- `schedule.retry_count` retries a start that the API refused.
- `tasks.max_retries` retries a task that failed, from the beginning. Set it to 0 for work that must
  not repeat.

Scheduler does not wait for the job, so a run that takes longer than the interval overlaps the next
one. Alert on failed executions, because a scheduled failure is otherwise silent.

## Naming

The job is `<prefix>-<name>`, where the prefix is `context.name_prefix` or
`<tenant>-<environment>-<component>`, capped at 63 characters by a precondition. The schedule has the
same name.

## Cost shape

Billed per vCPU-second and GiB-second while tasks run, and nothing between runs. Cost grows with
`tasks.count`, run time and `resources`. Each Cloud Scheduler job has a small flat monthly fee
beyond the free allowance, paused or not.

## Adopting an existing job

Set `name_override` to the job name, add an `import` block for the job, its invoker bindings and its
schedule, and require a plan that shows no changes (ADR-0013).

```hcl
import {
  to = module.ingest.google_cloud_run_v2_job.this[0]
  id = "projects/acme-prod/locations/us-east1/jobs/legacy-ingest"
}
```

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | Dedicated identity, no invokers, secrets by reference, Binary Authorization enforced; the schedule's account can start only this job | Every caller is a deliberate grant |
| Reliability | One task retry, three start retries, deletion protection | A retry repeats work, so tasks must be safe to run twice |
| Cost optimization | Billed only while tasks run; ten minute limit stops a hung task | Longer work must raise `tasks.timeout_seconds` |
| Operational excellence | Names and labels from context; schedule managed next to the job | Alerting on failures belongs to the root |
| Performance | One task | Split large work with `tasks.count` and `parallelism` |
| Sustainability | Nothing runs between executions | None |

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
| [google_cloud_run_v2_job.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/cloud_run_v2_job) | resource |
| [google_cloud_run_v2_job_iam_member.invoker](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/cloud_run_v2_job_iam_member) | resource |
| [google_cloud_run_v2_job_iam_member.schedule](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/cloud_run_v2_job_iam_member) | resource |
| [google_cloud_scheduler_job.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/cloud_scheduler_job) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| image | Image the job is created with, pinned by digest (<registry>/<repo>/<image>@sha256:<digest>) or by tag. After creation the deploy pipeline owns the image (gcloud run jobs update --image) and changes here are ignored, as for gcp/cloud-run-service (ADR-0019). | `string` | n/a | yes |
| name | Logical name of this job, unique within the component. Kebab-case. The job is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>. | `string` | n/a | yes |
| project_id | Project that runs the job. | `string` | n/a | yes |
| region | Region the job and its schedule run in, e.g. us-east1. | `string` | n/a | yes |
| service_account | Email of the service account the job runs as. Use a dedicated account with only the roles the job needs; without it, Cloud Run uses the Compute Engine default account, which usually holds Editor. | `string` | n/a | yes |
| args | Arguments to the entrypoint, replacing the image's CMD. Empty: the image's own. Never put secret values here: use secret_env or secret_files. | `list(string)` | `[]` | no |
| binary_authorization | Binary Authorization enforcement (module-standard MS-5.6, ADR-0022). Enabled by default: Cloud Run runs an execution only if the job's image satisfies the project's default policy, or the named Cloud Run platform policy when policy is set (projects/<p>/platforms/cloudRun/<policy>). The policy belongs to the project's root; a new project's default policy allows every image, so enabling this changes nothing until the root tightens it. Needs binaryauthorization.googleapis.com enabled in the project. enabled = false turns enforcement off. | ```object({ enabled = optional(bool, true) policy = optional(string) })``` | `{}` | no |
| command | Entrypoint, replacing the image's ENTRYPOINT. Empty: the image's own. | `list(string)` | `[]` | no |
| deletion_protection | When enabled, Terraform refuses to destroy the job. | ```object({ enabled = optional(bool, true) })``` | `{}` | no |
| enabled | Set false to create nothing. Every output is then null or empty. | `bool` | `true` | no |
| encryption | Customer-managed encryption of the container image at rest: a Cloud KMS key in the job's region. Null uses Google-managed keys. | ```object({ kms_key_name = optional(string) })``` | `{}` | no |
| env | Plain environment variables, by name. Never put secret values here: use secret_env. | `map(string)` | `{}` | no |
| invokers | Principals granted roles/run.invoker on this job, keyed by a stable name (MS-2.6), so a principal created in the same apply can be granted. They can start it as configured; overriding its arguments or environment needs a stronger role, granted elsewhere. The schedule's own account is granted automatically. | `map(string)` | `{}` | no |
| name_override | Verbatim job name, only for adopting a job that predates the naming convention (ADR-0013). Leave null for new jobs. | `string` | `null` | no |
| resources | CPU and memory limits of each task. | ```object({ cpu = optional(string, "1") memory = optional(string, "512Mi") })``` | `{}` | no |
| schedule | Run the job on a schedule through Cloud Scheduler: cron in unix-cron format, read in time_zone. service_account is the email Scheduler starts the job as; it must live in project_id, and the module grants it roles/run.invoker on this job only. paused keeps the schedule but stops it firing. retry_count retries a failed start, not a failed execution (tasks.max_retries does that). Null: no schedule. Needs cloudscheduler.googleapis.com. | ```object({ cron = string service_account = string time_zone = optional(string, "Etc/UTC") paused = optional(bool, false) retry_count = optional(number, 3) })``` | `null` | no |
| secret_env | Environment variables, each a Secret Manager reference read when a task starts, by name: secret is the secret's ID or id (gcp/secret's secret_id output), version a version number or latest. The service account needs roles/secretmanager.secretAccessor on each secret (gcp/secret's access input). | ```map(object({ secret = string version = optional(string, "latest") }))``` | `{}` | no |
| secret_files | Files mounted read-only, each from a Secret Manager reference, keyed by a volume name: secret as in secret_env, directory the absolute path to mount at, file the file's name in it. This is also how Cloud Run mounts a config file that isn't secret. The mount hides whatever the image has at directory. | ```map(object({ secret = string version = optional(string, "latest") directory = string file = string }))``` | `{}` | no |
| tasks | How one execution runs: count tasks, at most parallelism at a time (null: as many as possible), each allowed timeout_seconds and retried max_retries times when it fails. Each task reads CLOUD_RUN_TASK_INDEX to pick its share of the work. A retry runs the task again from the start, so set max_retries = 0 for work that must not repeat. | ```object({ count = optional(number, 1) parallelism = optional(number) max_retries = optional(number, 1) timeout_seconds = optional(number, 600) })``` | `{}` | no |
| vpc_access | Direct VPC egress: route the job's outbound traffic to private ranges (or all traffic) through a subnet, to reach private Cloud SQL or internal services. Null: no VPC access. | ```object({ network = string subnetwork = string egress = optional(string, "PRIVATE_RANGES_ONLY") })``` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| id | Job id, projects/<project>/locations/<region>/jobs/<name>. Null when the module is disabled. |
| name | Job name, for gcloud run jobs execute. Null when the module is disabled. |
| schedule_id | Cloud Scheduler job id. Null without a schedule or when the module is disabled. |
| service_account | Email of the identity the job runs as, for granting it access elsewhere. Null when the module is disabled. |
<!-- END_TF_DOCS -->
