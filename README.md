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

| Module | Purpose | Tag prefix | Registry mirror |
|---|---|---|---|
| [`gcp/gcs-bucket`](modules/gcp/gcs-bucket) | Cloud Storage bucket: uniform access, public access prevention, versioning with bounded retention, soft delete, deletion protection | `gcp-gcs-bucket-v` | `terraform-google-gcs-bucket` |
| [`gcp/project-services`](modules/gcp/project-services) | Enables the APIs a project needs, and never disables one on removal | `gcp-project-services-v` | `terraform-google-project-services` |
| [`gcp/service-account`](modules/gcp/service-account) | Service account, project roles and impersonation bindings; never a key | `gcp-service-account-v` | `terraform-google-service-account` |
| [`github/org-ruleset`](modules/github/org-ruleset) | Organisation ruleset on branches or tags, blocking deletion and force pushes by default | `github-org-ruleset-v` | `terraform-github-org-ruleset` |
| [`github/org-settings`](modules/github/org-settings) | Organisation settings and Actions permissions, every protection on, refusing destroy | `github-org-settings-v` | `terraform-github-org-settings` |
| [`github/repository`](modules/github/repository) | Repository settings, default-branch rules, labels and Actions variables | `github-repository-v` | `terraform-github-repository` |
| [`github/repository-environment`](modules/github/repository-environment) | Deployment environment that only named branches may deploy from, `main` by default | `github-repository-environment-v` | `terraform-github-repository-environment` |

Each module is released on its own tag. Pin it from this repository:

```hcl
module "uploads" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/gcs-bucket?ref=gcp-gcs-bucket-v0.2.0"
  # ...
}
```

Keep the `//` subdirectory form. Modules share `modules/_internal/context` by relative path, and
that resolves only when the whole repository is the downloaded package.

Once registry mirrors are enabled (ADR-0018), each release is also published to its read-only
mirror, so the same module can be pinned with a version constraint:

```hcl
module "uploads" {
  source  = "CatylAI/gcs-bucket/google"
  version = "~> 0.2"
  # ...
}
```

Mirrors take no issues or pull requests. Changes happen here.

## Using them in a root

[`templates/root-gcp`](templates/root-gcp) is the root layout the modules are designed for:

- one root per component
- `envs/common.tfvars` plus `envs/<env>.tfvars` and `envs/<env>.gcs.tfbackend` per environment
- `scripts/tf.sh <env> plan|apply`, which refuses the configurations that quietly do damage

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

- **Fetching the modules.** The `git::` source with a real release tag is proven only against a
  local clone, not yet against GitHub. The repository is not pushed.
- **Integration tests** (`command = apply`, MS-9.3) do not exist yet. They need a sandbox project.
  Unit tests use `mock_provider` and prove the configuration, not GCP's acceptance of it.
- **Release and CI workflows** have not run. release-please's handling of these per-module
  prefixed tags is configured from its documentation, and has not been exercised.
- **Dependabot and prefixed tags.** Whether Dependabot bumps prefixed module tags in consumers is
  unknown (ADR-0007).
- **Contract parity in CI.** The environment contract is checked against its source, the
  platform library's contract, only locally when `PLATFORM_LIBS_DIR` is set (ADR-0002).
- **Integration tests.** No sandbox project exists yet. The billing account is at its project
  limit.
- **Registry mirrors.** The `mirror` job in `release.yaml` has not run. It stays off until the
  mirror repositories, the App and `MIRRORS_ENABLED` exist (ADR-0018).
- **Running the gate.** It has run on macOS (bash 3.2, Terraform 1.16.4). It has not run on the
  CI image.
- **Agent review.** The `claude-review` workflow has not run. It stays off until the repository
  variable `AGENT_ENABLED` and the secret `CLAUDE_CODE_OAUTH_TOKEN` are set (ADR-0017).
