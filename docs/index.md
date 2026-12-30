# Modules by need

Start here when you know what you need and not which module provides it. Each row is one need, the
module that meets it, and the `source` line to write. Read the module's README before you call it:
it lists the defaults, the prerequisites and the inputs.

`vX.Y.Z` stands for the module's current release. That version is the module's value in
[`.release-please-manifest.json`](../.release-please-manifest.json), and the first snippet in the
module's README carries the whole line with it filled in. Pin the tag, never a branch (MS-10.2).

A need that is not here has no module yet.

The gate holds this page to the release manifest: every released module has at least one row, and
every row names a released module and that module's own tag (MS-10.10).

## Run code

| I need | Module | Source |
|---|---|---|
| A container that serves requests, internal-only and scaled to zero until you open it | [`gcp/cloud-run-service`](../modules/gcp/cloud-run-service) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/cloud-run-service?ref=gcp-cloud-run-service-vX.Y.Z` |
| A public HTTP endpoint or a webhook receiver, opened with a written justification | [`gcp/cloud-run-service`](../modules/gcp/cloud-run-service) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/cloud-run-service?ref=gcp-cloud-run-service-vX.Y.Z` |
| A one-off or scheduled task: a migration, an import, a nightly clean-up | [`gcp/cloud-run-job`](../modules/gcp/cloud-run-job) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/cloud-run-job?ref=gcp-cloud-run-job-vX.Y.Z` |
| A private Kubernetes cluster (GKE Autopilot) that only runs images Binary Authorization allows | [`gcp/gke-cluster`](../modules/gcp/gke-cluster) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/gke-cluster?ref=gcp-gke-cluster-vX.Y.Z` |
| A registry to push container images to and pull them from, with old images cleaned up | [`gcp/artifact-registry-repo`](../modules/gcp/artifact-registry-repo) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/artifact-registry-repo?ref=gcp-artifact-registry-repo-vX.Y.Z` |
| A pull-through cache of Docker Hub or another upstream registry | [`gcp/artifact-registry-repo`](../modules/gcp/artifact-registry-repo) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/artifact-registry-repo?ref=gcp-artifact-registry-repo-vX.Y.Z` |

## Store data and pass messages

| I need | Module | Source |
|---|---|---|
| A private Postgres database, with IAM logins and no passwords | [`gcp/cloud-sql-postgres`](../modules/gcp/cloud-sql-postgres) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/cloud-sql-postgres?ref=gcp-cloud-sql-postgres-vX.Y.Z` |
| A document database (Firestore) with point-in-time recovery | [`gcp/firestore-database`](../modules/gcp/firestore-database) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/firestore-database?ref=gcp-firestore-database-vX.Y.Z` |
| A bucket for files or uploads, never public by accident | [`gcp/gcs-bucket`](../modules/gcp/gcs-bucket) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/gcs-bucket?ref=gcp-gcs-bucket-vX.Y.Z` |
| An analytics dataset (BigQuery) whose partitions expire | [`gcp/bigquery-dataset`](../modules/gcp/bigquery-dataset) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/bigquery-dataset?ref=gcp-bigquery-dataset-vX.Y.Z` |
| A queue or event stream between services, pull or authenticated push, with a dead-letter topic | [`gcp/pubsub-topic`](../modules/gcp/pubsub-topic) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/pubsub-topic?ref=gcp-pubsub-topic-vX.Y.Z` |
| A place to hold a secret (an API key, a connection string) that workloads read by reference | [`gcp/secret`](../modules/gcp/secret) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/secret?ref=gcp-secret-vX.Y.Z` |

## Identity and access

| I need | Module | Source |
|---|---|---|
| An identity for a workload to run as, with only the roles it needs and never a key | [`gcp/service-account`](../modules/gcp/service-account) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/service-account?ref=gcp-service-account-vX.Y.Z` |
| A deploy identity for CI: the service account a pipeline impersonates | [`gcp/service-account`](../modules/gcp/service-account) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/service-account?ref=gcp-service-account-vX.Y.Z` |
| Keyless sign-in to Google Cloud from GitHub Actions or a Kubernetes cluster (workload identity federation) | [`gcp/workload-identity-pool`](../modules/gcp/workload-identity-pool) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/workload-identity-pool?ref=gcp-workload-identity-pool-vX.Y.Z` |
| Sign-in for the people who use a web page (Firebase Authentication) and its browser key | [`gcp/firebase-web-app`](../modules/gcp/firebase-web-app) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/firebase-web-app?ref=gcp-firebase-web-app-vX.Y.Z` |

## Project and network

| I need | Module | Source |
|---|---|---|
| The Google APIs a project needs, switched on and never switched off by a removal | [`gcp/project-services`](../modules/gcp/project-services) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/project-services?ref=gcp-project-services-vX.Y.Z` |
| A private network: subnets, outbound internet through Cloud NAT, and private access to managed databases | [`gcp/vpc-network`](../modules/gcp/vpc-network) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/vpc-network?ref=gcp-vpc-network-vX.Y.Z` |

## Logs, alerts and dashboards

| I need | Module | Source |
|---|---|---|
| Log retention, exclusions for noise, log buckets of their own, and metrics counted from log lines | [`gcp/logging`](../modules/gcp/logging) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/logging?ref=gcp-logging-vX.Y.Z` |
| Alerts written in PromQL, uptime checks and notification channels in Cloud Monitoring | [`gcp/monitoring`](../modules/gcp/monitoring) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/monitoring?ref=gcp-monitoring-vX.Y.Z` |
| A dashboard for one service in Cloud Monitoring, with nothing to host | [`gcp/service-dashboard`](../modules/gcp/service-dashboard) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/service-dashboard?ref=gcp-service-dashboard-vX.Y.Z` |
| One page for a whole environment in Cloud Monitoring: every service and database side by side | [`gcp/platform-dashboard`](../modules/gcp/platform-dashboard) | `git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/platform-dashboard?ref=gcp-platform-dashboard-vX.Y.Z` |
| Burn-rate alerts, an SLO and a dashboard for a service in Grafana | [`grafana/service`](../modules/grafana/service) | `git::https://github.com/CatylAI/terraform-modules.git//modules/grafana/service?ref=grafana-service-vX.Y.Z` |
| What a Grafana shares across services: Google data sources, who is told about an alert, an alarm for the monitoring itself | [`grafana/platform`](../modules/grafana/platform) | `git::https://github.com/CatylAI/terraform-modules.git//modules/grafana/platform?ref=grafana-platform-vX.Y.Z` |
| Burn-rate alerts, an SLO, monitors and a dashboard for a service in Datadog | [`datadog/service`](../modules/datadog/service) | `git::https://github.com/CatylAI/terraform-modules.git//modules/datadog/service?ref=datadog-service-vX.Y.Z` |
| What a Datadog organization shares: Google metrics without a key, log indexes and pipelines, a sensitive-data scanner | [`datadog/platform`](../modules/datadog/platform) | `git::https://github.com/CatylAI/terraform-modules.git//modules/datadog/platform?ref=datadog-platform-vX.Y.Z` |

## GitHub

| I need | Module | Source |
|---|---|---|
| A repository with its settings, a protected default branch, labels and Actions variables | [`github/repository`](../modules/github/repository) | `git::https://github.com/CatylAI/terraform-modules.git//modules/github/repository?ref=github-repository-vX.Y.Z` |
| A deployment environment that only named branches may deploy from, with optional reviewers | [`github/repository-environment`](../modules/github/repository-environment) | `git::https://github.com/CatylAI/terraform-modules.git//modules/github/repository-environment?ref=github-repository-environment-vX.Y.Z` |
| A rule for branches or tags across an organisation's repositories: no deletion, no force push, reviewed pull requests | [`github/org-ruleset`](../modules/github/org-ruleset) | `git::https://github.com/CatylAI/terraform-modules.git//modules/github/org-ruleset?ref=github-org-ruleset-vX.Y.Z` |
| An organisation's settings and what GitHub Actions may do in it | [`github/org-settings`](../modules/github/org-settings) | `git::https://github.com/CatylAI/terraform-modules.git//modules/github/org-settings?ref=github-org-settings-vX.Y.Z` |
| A GitHub App installation given access to named repositories | [`github/app-installation`](../modules/github/app-installation) | `git::https://github.com/CatylAI/terraform-modules.git//modules/github/app-installation?ref=github-app-installation-vX.Y.Z` |
