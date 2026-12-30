# Architecture decision records

## Conventions (lib-platform's, verbatim in substance)

- One file per decision: `NNNN-short-slug.md`, four digits. Numbers are never reused.
- Status is one of `Proposed`, `Accepted`, `Superseded by ADR-NNNN`. The file's status line
  matches its row here.
- An ADR is added or amended **in the same change as the code**.
- Another repository's ADR is cited with that repository's name (`lib-platform ADR-0003`).
- CI is cited by job name, never by file and line number.
- Superseded text moves to `docs/adr/archive/`; it is never deleted.
- A deviation from `docs/spec/module-standard.md` is a decision. A chosen deviation names who
  signed it off.
- `Decided by:` is on every record. While a record is `Proposed` it starts with `pending`, and the
  person who accepts it replaces that with their name and the date. The gate checks both.

## Index

| ADR | Title | Status |
|---|---|---|
| [0001](0001-monorepo-per-module-tags.md) | One repository for every module; one release-please component and tag per module | Accepted |
| [0002](0002-environment-enum-from-lib-platform.md) | The environment enum is lib-platform's: local, test, dev, uat, staging, prod | Accepted |
| [0003](0003-one-root-env-tfvars-no-terragrunt.md) | One root per component, environments as tfvars and backend files; no Terragrunt, no workspaces | Accepted |
| [0004](0004-gcp-first-aws-deferred.md) | v1 covers GCP, GitHub and Google Workspace; AWS modules wait for a live consumer | Accepted |
| [0005](0005-trivy-over-checkov.md) | trivy is the security scanner | Accepted |
| [0006](0006-secrets-by-reference.md) | Modules never take a secret value; secrets are references or write-only arguments | Accepted |
| [0007](0007-version-policy.md) | Version floors with major caps in modules; exact pins in roots | Accepted |
| [0008](0008-module-input-contract.md) | Every module takes context, name and enabled; groups are optional-attribute objects | Accepted |
| [0009](0009-ci-from-actions-library.md) | CI workflows come from the shared GitHub Actions library | Accepted, amended by ADR-0014 |
| [0010](0010-supersedes-prior-standards.md) | This standard supersedes the four prior Terraform documents | Accepted |
| [0011](0011-deletion-protection-without-variable-prevent-destroy.md) | Data protection uses provider-native deletion settings; prevent_destroy is literal only | Accepted |
| [0012](0012-internal-change-bumps-dependents.md) | A change to _internal bumps every dependent module through .context-digest | Accepted |
| [0013](0013-name-override-for-adoption.md) | name_override exists only to adopt existing resources with zero diff | Accepted |
| [0014](0014-public-distribution.md) | The repository is public, with its own CI; registry mirrors are a later option | Accepted, amended by ADR-0026 |
| [0015](0015-scale-and-cost-defaults.md) | Safety is a default, capacity is an input; accumulating data has bounded retention | Accepted |
| [0016](0016-github-modules-naming.md) | GitHub modules use names verbatim and carry no labels | Accepted |
| [0017](0017-agent-review-workflow.md) | Same-repository pull requests get an advisory agent review from an inline workflow | Accepted |
| [0018](archive/0018-registry-mirrors.md) | Released modules are published to read-only registry mirrors | Superseded by ADR-0026 |
| [0019](0019-pipeline-owns-cloud-run-image.md) | The deploy pipeline owns the Cloud Run image; the module seeds it and then ignores it | Accepted, amended by ADR-0035 |
| [0020](0020-unauthenticated-via-invoker-iam-disabled.md) | Unauthenticated Cloud Run turns the invoker check off instead of granting allUsers | Accepted, amended by ADR-0025 |
| [0021](0021-two-zones-by-default.md) | Redundancy across zones is a safety default; a second region is capacity | Accepted |
| [0022](0022-binary-authorization-by-default.md) | Compute modules enforce the project's Binary Authorization policy by default | Accepted |
| [0023](0023-github-security-defaults.md) | GitHub modules default to the strict values; bypasses are MS-5.3 openings | Accepted, amended by ADR-0036 |
| [0024](0024-gke-dns-endpoint-access.md) | GKE clusters are reached through the IAM-authorized DNS-based endpoint by default | Accepted |
| [0025](0025-unauthenticated-on-internal-only-ingress.md) | The invoker check can also be off behind internal-only ingress | Accepted |
| [0026](0026-retire-registry-mirrors.md) | Registry mirrors are retired; git tags are the only published form | Accepted |
| [0027](0027-observability-providers-share-one-core.md) | Datadog and Grafana modules share one interface and one provider-neutral core | Accepted |
| [0028](0028-grafana-reads-google-as-itself.md) | Grafana reads Google Cloud with its own identity, and monitoring is itself monitored | Accepted |
| [0035](0035-choose-the-cloud-run-image-owner.md) | The caller chooses who owns a Cloud Run image; the pipeline stays the default | Accepted |
| [0036](0036-repository-dependabot-security-updates.md) | github/repository can manage Dependabot security updates; unmanaged by default | Accepted |
| [0037](0037-dashboards-are-defined-once.md) | Dashboards are defined once and drawn for Cloud Monitoring and Grafana | Accepted |
| [0038](0038-null-as-a-value-of-its-own.md) | Two inputs with a default keep accepting null, because null means something | Proposed |
| [0039](0039-service-objectives-opt-in-or-explicit.md) | Whether a service without an objective must say so | Proposed |
