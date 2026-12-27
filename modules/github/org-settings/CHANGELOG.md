# Changelog

## [0.2.2](https://github.com/CatylAI/terraform-modules/compare/github-org-settings-v0.2.1...github-org-settings-v0.2.2) (2026-12-27)


### Bug Fixes

* **context:** accept Datadog and Grafana modules, and add their shared core ([#83](https://github.com/CatylAI/terraform-modules/issues/83)) ([84c9877](https://github.com/CatylAI/terraform-modules/commit/84c9877c41ec3099d063b366334c64d86c3ba196))

## [0.2.1](https://github.com/CatylAI/terraform-modules/compare/github-org-settings-v0.2.0...github-org-settings-v0.2.1) (2026-12-09)


### Bug Fixes

* **github-org-settings:** make the two-factor check opt-in ([#64](https://github.com/CatylAI/terraform-modules/issues/64)) ([1e84159](https://github.com/CatylAI/terraform-modules/commit/1e84159d8234f988402031ba44bd259f36d42649))

## [0.2.0](https://github.com/CatylAI/terraform-modules/compare/github-org-settings-v0.1.0...github-org-settings-v0.2.0) (2026-12-09)


### ⚠ BREAKING CHANGES

* **github-repository,github-org-ruleset,github-org-settings,github-repository-environment,github-app-installation:** strict security defaults (ADR-0023) ([#47](https://github.com/CatylAI/terraform-modules/issues/47))
* **gcp-cloud-run-service,gcp-artifact-registry-repo,gcp-pubsub-topic,gcp-service-account:** `gcp/cloud-run-service` enforces Binary Authorization by default (in-place update; needs `binaryauthorization.googleapis.com`; opt out with `binary_authorization = { enabled = false }`). `gcp/service-account` rejects project-wide impersonation and IAM-admin roles in `project_roles`, and pool-wide principal sets and `domain:` members in `impersonation`. `_internal/context` rejects `public-access` and more than 57 caller labels in every module.

### Features

* **gcp-cloud-run-service,gcp-artifact-registry-repo,gcp-pubsub-topic,gcp-service-account:** security defaults from the 2026-12-09 audit ([#46](https://github.com/CatylAI/terraform-modules/issues/46)) ([d79c775](https://github.com/CatylAI/terraform-modules/commit/d79c77531e8c019d9a6a29d588a68bebab8fee77))
* **github-repository,github-org-ruleset,github-org-settings,github-repository-environment,github-app-installation:** strict security defaults (ADR-0023) ([#47](https://github.com/CatylAI/terraform-modules/issues/47)) ([d5c898a](https://github.com/CatylAI/terraform-modules/commit/d5c898a0413b29f2411210bd92b635646c3629c5))

## 0.1.0 (2026-11-21)


### Features

* release the four GitHub modules github-org consumes ([#8](https://github.com/CatylAI/terraform-modules/issues/8)) ([6d219b1](https://github.com/CatylAI/terraform-modules/commit/6d219b10f09a98548657a1fc69d3f70eb68c79b9))
