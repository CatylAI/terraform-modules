# Adoption by module

How far each released module is from 1.0.0. A module leaves 0.x when its first consumer has moved onto it
with a plan that changes nothing (MS-10.3). Its version is in
[`.release-please-manifest.json`](../.release-please-manifest.json).

- **Consumers** counts the live roots that pin the module. It is a count and never a name: this repository
  is public (MS-15.1).
- **Zero-diff migrations** counts the consumers whose existing resources moved onto the module with a plan
  of 0 to add, 0 to change and 0 to destroy (ADR-0013), and were applied. A plan alone does not count.
- **not recorded** means that nothing in this repository says. It does not mean none.
- A count carries the date it was true and where that is written.

The checklist for each consumer, with names, is kept with the owning organisation's private plans. Whoever
completes a step there changes the count here.

| Module | Consumers | Zero-diff migrations | What blocks 1.0.0 |
|---|---|---|---|
| [`datadog/platform`](../modules/datadog/platform) | 0 (2026-12-27, ADR-0027) | 0 (2026-12-27, ADR-0027) | no live root; the exit condition is in [ADR-0027](adr/0027-observability-providers-share-one-core.md) |
| [`datadog/service`](../modules/datadog/service) | 0 (2026-12-27, ADR-0027) | 0 (2026-12-27, ADR-0027) | no live root; the exit condition is in [ADR-0027](adr/0027-observability-providers-share-one-core.md) |
| [`gcp/artifact-registry-repo`](../modules/gcp/artifact-registry-repo) | at least 1 (2026-12-09, #46) | not recorded | no zero-diff migration recorded; read-only plans showed label and `deletion_policy` changes (#115) |
| [`gcp/bigquery-dataset`](../modules/gcp/bigquery-dataset) | not recorded | not recorded | no zero-diff migration recorded |
| [`gcp/cloud-run-job`](../modules/gcp/cloud-run-job) | not recorded | not recorded | no zero-diff migration recorded; read-only plans showed label and `timeouts` changes (#114) |
| [`gcp/cloud-run-service`](../modules/gcp/cloud-run-service) | at least 1 (2026-12-09, #46) | not recorded | no zero-diff migration recorded; read-only plans showed label changes (#113) |
| [`gcp/cloud-sql-postgres`](../modules/gcp/cloud-sql-postgres) | not recorded | not recorded | no zero-diff migration recorded |
| [`gcp/firebase-web-app`](../modules/gcp/firebase-web-app) | not recorded | not recorded | no zero-diff migration recorded; planned offline only (#104) |
| [`gcp/firestore-database`](../modules/gcp/firestore-database) | not recorded | not recorded | no zero-diff migration recorded; planned offline only (#103) |
| [`gcp/gcs-bucket`](../modules/gcp/gcs-bucket) | at least 1 (2026-12-09, #46) | not recorded | no zero-diff migration recorded |
| [`gcp/gke-cluster`](../modules/gcp/gke-cluster) | not recorded | not recorded | no zero-diff migration recorded |
| [`gcp/logging`](../modules/gcp/logging) | not recorded | not recorded | no zero-diff migration recorded |
| [`gcp/monitoring`](../modules/gcp/monitoring) | not recorded | not recorded | no zero-diff migration recorded |
| [`gcp/platform-dashboard`](../modules/gcp/platform-dashboard) | not recorded | not recorded | no zero-diff migration recorded |
| [`gcp/project-services`](../modules/gcp/project-services) | not recorded | not recorded | no zero-diff migration recorded |
| [`gcp/pubsub-topic`](../modules/gcp/pubsub-topic) | at least 1 (2026-12-09, #46) | not recorded | no zero-diff migration recorded |
| [`gcp/secret`](../modules/gcp/secret) | not recorded | not recorded | no zero-diff migration recorded |
| [`gcp/service-account`](../modules/gcp/service-account) | not recorded | not recorded | no zero-diff migration recorded |
| [`gcp/service-dashboard`](../modules/gcp/service-dashboard) | at least 1 (2026-12-30, #129) | not recorded | no zero-diff migration recorded |
| [`gcp/vpc-network`](../modules/gcp/vpc-network) | not recorded | not recorded | no zero-diff migration recorded; planned offline only (#102) |
| [`gcp/workload-identity-pool`](../modules/gcp/workload-identity-pool) | not recorded | not recorded | no zero-diff migration recorded; planned offline only (#110) |
| [`github/app-installation`](../modules/github/app-installation) | not recorded | not recorded | no zero-diff migration recorded |
| [`github/org-ruleset`](../modules/github/org-ruleset) | not recorded | not recorded | no zero-diff migration recorded |
| [`github/org-settings`](../modules/github/org-settings) | not recorded | not recorded | no zero-diff migration recorded |
| [`github/repository`](../modules/github/repository) | not recorded | not recorded | no zero-diff migration recorded |
| [`github/repository-environment`](../modules/github/repository-environment) | not recorded | not recorded | no zero-diff migration recorded |
| [`grafana/platform`](../modules/grafana/platform) | 0 (2026-12-27, ADR-0027) | 0 (2026-12-27, ADR-0027) | no live root; the exit condition is in [ADR-0027](adr/0027-observability-providers-share-one-core.md) |
| [`grafana/service`](../modules/grafana/service) | 0 (2026-12-27, ADR-0027) | 0 (2026-12-27, ADR-0027) | no live root; the exit condition is in [ADR-0027](adr/0027-observability-providers-share-one-core.md) |

The gate fails when a released module has no row, when a row names a module that is not released, and when
a count is neither a number nor `not recorded` (MS-10.11, `scripts/check_invariants.py`). It cannot tell
whether a count is right.
