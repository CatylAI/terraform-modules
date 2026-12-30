# Changelog

## [0.2.1](https://github.com/CatylAI/terraform-modules/compare/gcp-pubsub-topic-v0.2.0...gcp-pubsub-topic-v0.2.1) (2026-12-27)


### Bug Fixes

* **context:** accept Datadog and Grafana modules, and add their shared core ([#83](https://github.com/CatylAI/terraform-modules/issues/83)) ([84c9877](https://github.com/CatylAI/terraform-modules/commit/84c9877c41ec3099d063b366334c64d86c3ba196))

## [0.2.0](https://github.com/CatylAI/terraform-modules/compare/gcp-pubsub-topic-v0.1.0...gcp-pubsub-topic-v0.2.0) (2026-12-09)


### ⚠ BREAKING CHANGES

* **gcp-cloud-run-service,gcp-artifact-registry-repo,gcp-pubsub-topic,gcp-service-account:** `gcp/cloud-run-service` enforces Binary Authorization by default (in-place update; needs `binaryauthorization.googleapis.com`; opt out with `binary_authorization = { enabled = false }`). `gcp/service-account` rejects project-wide impersonation and IAM-admin roles in `project_roles`, and pool-wide principal sets and `domain:` members in `impersonation`. `_internal/context` rejects `public-access` and more than 57 caller labels in every module.

### Features

* **gcp-cloud-run-service,gcp-artifact-registry-repo,gcp-pubsub-topic,gcp-service-account:** security defaults from the 2026-12-09 audit ([#46](https://github.com/CatylAI/terraform-modules/issues/46)) ([d79c775](https://github.com/CatylAI/terraform-modules/commit/d79c77531e8c019d9a6a29d588a68bebab8fee77))

## 0.1.0 (2026-12-09)


### Features

* **gcp-cloud-run-service,gcp-pubsub-topic,gcp-artifact-registry-repo:** add modules ([#37](https://github.com/CatylAI/terraform-modules/issues/37)) ([fa95e73](https://github.com/CatylAI/terraform-modules/commit/fa95e73fee50f6663fdc69de4a689d578630f19d))
