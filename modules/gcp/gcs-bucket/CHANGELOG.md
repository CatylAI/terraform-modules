# Changelog

## [0.3.2](https://github.com/CatylAI/terraform-modules/compare/gcp-gcs-bucket-v0.3.1...gcp-gcs-bucket-v0.3.2) (2026-12-30)


### Bug Fixes

* **gcp-artifact-registry-repo,gcp-gcs-bucket,gcp-secret,gcp-service-account:** say what to use instead of a basic role ([#150](https://github.com/CatylAI/terraform-modules/issues/150)) ([e1d1793](https://github.com/CatylAI/terraform-modules/commit/e1d1793c6333d3e18e47c52beb67ef02610f6031))

## [0.3.1](https://github.com/CatylAI/terraform-modules/compare/gcp-gcs-bucket-v0.3.0...gcp-gcs-bucket-v0.3.1) (2026-12-27)


### Bug Fixes

* **context:** accept Datadog and Grafana modules, and add their shared core ([#83](https://github.com/CatylAI/terraform-modules/issues/83)) ([84c9877](https://github.com/CatylAI/terraform-modules/commit/84c9877c41ec3099d063b366334c64d86c3ba196))

## [0.3.0](https://github.com/CatylAI/terraform-modules/compare/gcp-gcs-bucket-v0.2.1...gcp-gcs-bucket-v0.3.0) (2026-12-09)


### ⚠ BREAKING CHANGES

* **gcp-cloud-run-service,gcp-artifact-registry-repo,gcp-pubsub-topic,gcp-service-account:** `gcp/cloud-run-service` enforces Binary Authorization by default (in-place update; needs `binaryauthorization.googleapis.com`; opt out with `binary_authorization = { enabled = false }`). `gcp/service-account` rejects project-wide impersonation and IAM-admin roles in `project_roles`, and pool-wide principal sets and `domain:` members in `impersonation`. `_internal/context` rejects `public-access` and more than 57 caller labels in every module.

### Features

* **gcp-cloud-run-service,gcp-artifact-registry-repo,gcp-pubsub-topic,gcp-service-account:** security defaults from the 2026-12-09 audit ([#46](https://github.com/CatylAI/terraform-modules/issues/46)) ([d79c775](https://github.com/CatylAI/terraform-modules/commit/d79c77531e8c019d9a6a29d588a68bebab8fee77))

## [0.2.1](https://github.com/CatylAI/terraform-modules/compare/gcp-gcs-bucket-v0.2.0...gcp-gcs-bucket-v0.2.1) (2026-12-01)


### Bug Fixes

* **gcs-bucket:** send no custom attributes as null so adopted notifications are not replaced ([#27](https://github.com/CatylAI/terraform-modules/issues/27)) ([47499e1](https://github.com/CatylAI/terraform-modules/commit/47499e1af8ddc4ffa6c5a1d0474326366d7f81c7))

## [0.2.0](https://github.com/CatylAI/terraform-modules/compare/gcp-gcs-bucket-v0.1.0...gcp-gcs-bucket-v0.2.0) (2026-11-27)


### ⚠ BREAKING CHANGES

* key IAM members and publisher grants by stable names (gcs-bucket, service-account) ([#17](https://github.com/CatylAI/terraform-modules/issues/17))

### Bug Fixes

* key IAM members and publisher grants by stable names (gcs-bucket, service-account) ([#17](https://github.com/CatylAI/terraform-modules/issues/17)) ([b83fc36](https://github.com/CatylAI/terraform-modules/commit/b83fc3634725c4b3e7829286ed6b559503cdefdd))

## 0.1.0 (2026-11-20)


### Features

* wave 0 foundation for the module monorepo ([a504b79](https://github.com/CatylAI/terraform-modules/commit/a504b794ea2bf1739f9628d0f1e41cdbcb219bae))
