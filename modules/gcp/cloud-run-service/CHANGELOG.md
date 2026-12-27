# Changelog

## [0.4.0](https://github.com/CatylAI/terraform-modules/compare/gcp-cloud-run-service-v0.3.0...gcp-cloud-run-service-v0.4.0) (2026-12-27)


### Features

* **gcp-cloud-run-service:** let Terraform own the image, and adopt a live revision unchanged ([#113](https://github.com/CatylAI/terraform-modules/issues/113)) ([396dcb0](https://github.com/CatylAI/terraform-modules/commit/396dcb0d889de77ff26aa964eab358e7c2b8c542))


### Bug Fixes

* **context:** accept Datadog and Grafana modules, and add their shared core ([#83](https://github.com/CatylAI/terraform-modules/issues/83)) ([84c9877](https://github.com/CatylAI/terraform-modules/commit/84c9877c41ec3099d063b366334c64d86c3ba196))

## [0.3.0](https://github.com/CatylAI/terraform-modules/compare/gcp-cloud-run-service-v0.2.0...gcp-cloud-run-service-v0.3.0) (2026-12-25)


### Features

* **gcp-cloud-run-service:** add mounted files, arguments, internal-only ingress and sandboxes ([#71](https://github.com/CatylAI/terraform-modules/issues/71)) ([b70e45e](https://github.com/CatylAI/terraform-modules/commit/b70e45e4d83847a3fa5b93821cd74e9fd328ab8d))

## [0.2.0](https://github.com/CatylAI/terraform-modules/compare/gcp-cloud-run-service-v0.1.0...gcp-cloud-run-service-v0.2.0) (2026-12-09)


### ⚠ BREAKING CHANGES

* **gcp-cloud-run-service,gcp-artifact-registry-repo,gcp-pubsub-topic,gcp-service-account:** `gcp/cloud-run-service` enforces Binary Authorization by default (in-place update; needs `binaryauthorization.googleapis.com`; opt out with `binary_authorization = { enabled = false }`). `gcp/service-account` rejects project-wide impersonation and IAM-admin roles in `project_roles`, and pool-wide principal sets and `domain:` members in `impersonation`. `_internal/context` rejects `public-access` and more than 57 caller labels in every module.

### Features

* **gcp-cloud-run-service,gcp-artifact-registry-repo,gcp-pubsub-topic,gcp-service-account:** security defaults from the 2026-12-09 audit ([#46](https://github.com/CatylAI/terraform-modules/issues/46)) ([d79c775](https://github.com/CatylAI/terraform-modules/commit/d79c77531e8c019d9a6a29d588a68bebab8fee77))

## 0.1.0 (2026-12-09)


### Features

* **gcp-cloud-run-service,gcp-pubsub-topic,gcp-artifact-registry-repo:** add modules ([#37](https://github.com/CatylAI/terraform-modules/issues/37)) ([fa95e73](https://github.com/CatylAI/terraform-modules/commit/fa95e73fee50f6663fdc69de4a689d578630f19d))
