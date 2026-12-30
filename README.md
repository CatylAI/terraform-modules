# terraform-modules

Opinionated Terraform modules that are secure by default, typed end to end, and configured from
tfvars. Every module follows one standard,
[`docs/spec/module-standard.md`](docs/spec/module-standard.md):

- **One input shape.** `context`, `name` and `enabled` lead every module. Settings come in typed
  groups whose optional attributes carry production-safe defaults, so you override one attribute
  and keep the rest.
- **Secure by default, and parity by construction.** Encryption, deletion protection, private
  access and least-privilege IAM are the defaults. Modules never branch on the environment, so
  dev and prod run the same code and differ only in tfvars.
- **Startup to growth.** Safety is a default; capacity is an input. Nothing reserves capacity by
  default, and anything that accumulates data expires by default. Growing is a tfvars change, not
  a module swap.
- **Public-ready.** No organisation-specific values. Your tenants, environments and naming are
  inputs.

## Modules

Looking for a module by what you need ("a private Postgres database", "a deploy identity for CI")?
Use [the index by need](docs/index.md). The table below is the same catalogue by name. The gate
holds both to the release manifest, so neither can miss a released module.

| Module | Purpose | Tag prefix |
|---|---|---|
| [`datadog/platform`](modules/datadog/platform) | What a whole Datadog organization shares: keyless Google metrics, log indexes, pipelines and metrics, a sensitive-data scanner, and monitoring of the monitoring | `datadog-platform-v` |
| [`datadog/service`](modules/datadog/service) | One service's dashboard, monitors and SLO in Datadog, from the same inputs as `grafana/service` | `datadog-service-v` |
| [`gcp/artifact-registry-repo`](modules/gcp/artifact-registry-repo) | Docker repository, or a pull-through cache of an upstream registry, with bounded retention | `gcp-artifact-registry-repo-v` |
| [`gcp/bigquery-dataset`](modules/gcp/bigquery-dataset) | BigQuery dataset with bounded partition retention and additive access bindings | `gcp-bigquery-dataset-v` |
| [`gcp/cloud-run-job`](modules/gcp/cloud-run-job) | Cloud Run job, started by a pipeline, by a person or on a schedule | `gcp-cloud-run-job-v` |
| [`gcp/cloud-run-service`](modules/gcp/cloud-run-service) | Cloud Run service: internal-only and scaled to zero by default, with probes, secrets by reference and explicit invokers | `gcp-cloud-run-service-v` |
| [`gcp/cloud-sql-postgres`](modules/gcp/cloud-sql-postgres) | Cloud SQL for PostgreSQL with a private address only and IAM logins, never a password | `gcp-cloud-sql-postgres-v` |
| [`gcp/firebase-web-app`](modules/gcp/firebase-web-app) | Firebase sign-in configuration and a browser key held to one web page | `gcp-firebase-web-app-v` |
| [`gcp/firestore-database`](modules/gcp/firestore-database) | Firestore database in native mode, protected from deletion, with point-in-time recovery | `gcp-firestore-database-v` |
| [`gcp/gcs-bucket`](modules/gcp/gcs-bucket) | Cloud Storage bucket: uniform access, public access prevention, versioning with bounded retention, soft delete, deletion protection | `gcp-gcs-bucket-v` |
| [`gcp/gke-cluster`](modules/gcp/gke-cluster) | Private GKE Autopilot cluster, reached through its IAM-authorized DNS endpoint, enforcing Binary Authorization | `gcp-gke-cluster-v` |
| [`gcp/logging`](modules/gcp/logging) | A project's log retention, exclusions, buckets of their own and log-based metrics | `gcp-logging-v` |
| [`gcp/monitoring`](modules/gcp/monitoring) | Alerts, uptime checks, dashboards and notification channels in Cloud Monitoring | `gcp-monitoring-v` |
| [`gcp/platform-dashboard`](modules/gcp/platform-dashboard) | One Cloud Monitoring page for a whole environment's services and databases | `gcp-platform-dashboard-v` |
| [`gcp/project-services`](modules/gcp/project-services) | Enables the APIs a project needs, and never disables one on removal | `gcp-project-services-v` |
| [`gcp/pubsub-topic`](modules/gcp/pubsub-topic) | Pub/Sub topic with pull subscriptions and a dead-letter topic | `gcp-pubsub-topic-v` |
| [`gcp/secret`](modules/gcp/secret) | Secret Manager container and its access bindings; never a secret value | `gcp-secret-v` |
| [`gcp/service-account`](modules/gcp/service-account) | Service account, project roles and impersonation bindings; never a key | `gcp-service-account-v` |
| [`gcp/service-dashboard`](modules/gcp/service-dashboard) | One service's dashboard in Cloud Monitoring, with the same charts as `grafana/service` | `gcp-service-dashboard-v` |
| [`gcp/vpc-network`](modules/gcp/vpc-network) | Custom-mode VPC network with subnets, optional Cloud NAT and private services access | `gcp-vpc-network-v` |
| [`gcp/workload-identity-pool`](modules/gcp/workload-identity-pool) | Keyless sign-in to Google Cloud for GitHub Actions and Kubernetes, through OIDC providers | `gcp-workload-identity-pool-v` |
| [`github/app-installation`](modules/github/app-installation) | Attaches a GitHub App installation to repositories | `github-app-installation-v` |
| [`github/org-ruleset`](modules/github/org-ruleset) | Organisation ruleset on branches or tags, blocking deletion and force pushes by default | `github-org-ruleset-v` |
| [`github/org-settings`](modules/github/org-settings) | Organisation settings and Actions permissions, every protection on, refusing destroy | `github-org-settings-v` |
| [`github/repository`](modules/github/repository) | Repository settings, default-branch rules, labels and Actions variables | `github-repository-v` |
| [`github/repository-environment`](modules/github/repository-environment) | Deployment environment that only named branches may deploy from, `main` by default | `github-repository-environment-v` |
| [`grafana/platform`](modules/grafana/platform) | What a whole Grafana shares: Google data sources, contact points and routes, an alarm for the monitoring itself, and an overview | `grafana-platform-v` |
| [`grafana/service`](modules/grafana/service) | One service's dashboard, alerts and SLO in Grafana, from Google Cloud Monitoring or any Prometheus | `grafana-service-v` |

Each module is released on its own tag. Pin it from this repository:

```hcl
module "uploads" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/gcs-bucket?ref=gcp-gcs-bucket-v0.3.1" # x-release-please-version
  # ...
}
```

The trailing comment lets this repository's releases keep the snippets current; leave it out of your own
code. Keep the `//` subdirectory form. Modules share `modules/_internal/context` by relative path, and
that resolves only when the whole repository is the downloaded package.

Git tags are the only published form. Registry mirrors were retired (ADR-0026).

## Using them in a root

[`templates/root-gcp`](templates/root-gcp) is the root layout the modules are designed for:

- one root per component
- `envs/common.tfvars` plus `envs/<env>.tfvars` and `envs/<env>.gcs.tfbackend` per environment
- `scripts/tf.sh <env> plan|apply`, which refuses the configurations that quietly do damage
- `CLAUDE.md`, the rules a coding agent follows in the root: the module index first, a pinned
  module instead of a raw resource, and a request here when no module fits

## Guides

- [Adoption by module](docs/adoption.md): how many consumers each module has, and what blocks its 1.0.0
- [Objectives and error budgets](docs/guides/slo-and-error-budgets.md): choosing a target, the alerts
  that follow from it, and a policy template
- [Runbook standard](docs/guides/runbook-standard.md): when an alert needs one, what it holds, and a
  template
- [Auditing a root](docs/guides/auditing-a-root.md): `scripts/audit_root.py` lists the resources in an
  existing root that a module covers, and the module calls that are unpinned or behind
- [Renaming and removing](docs/guides/renaming-and-removal.md): anything another repository reads, and
  how to pin a value safely

## Contributing

```bash
scripts/gate.sh          # everything CI runs
scripts/gate.sh --fix    # fmt, README docs and context digests, then check
```

The gate needs Terraform at the version in `.terraform-version` (tfenv reads it), plus tflint,
trivy and terraform-docs. `scripts/install-tools.sh` installs pinned, checksum-verified versions on
Linux.

Conventional Commits, scoped to the module: `feat(gcp-gcs-bucket): ...`. Decisions live in
[`docs/adr/`](docs/adr/README.md). A decision or a deviation from the standard gets an ADR in the
same change.

## Not yet verified

- **Integration tests** (`command = apply`, MS-9.3) do not exist yet. They need a sandbox project, and
  there is none. Unit tests use `mock_provider` and prove the configuration, not GCP's acceptance of
  it.
- **Contract parity in CI.** The environment contract is checked against its source, the
  platform library's contract, only locally when `PLATFORM_LIBS_DIR` is set (ADR-0002).
- **Agent review.** The `claude-review` job has never run: every run so far was skipped or stopped before
  it. It stays off until the repository variable `AGENT_ENABLED` and the secret
  `CLAUDE_CODE_OAUTH_TOKEN` are set (ADR-0017).
