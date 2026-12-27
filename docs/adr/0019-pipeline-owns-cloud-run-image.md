# ADR-0019: The deploy pipeline owns the Cloud Run image; the module seeds it and then ignores it

Status: Accepted, amended by ADR-0035
Decided by: Shawn LoPresto, 2026-12-08 ("Pipeline owns it", choosing between pipeline-owned and
Terraform-owned images while fitting gcp/cloud-run-service to its first consumer)

## Context

- `gcp/cloud-run-service` took `image` as an input and managed it like every other attribute. A
  deploy that ran `gcloud run deploy` would be rolled back to `var.image` by the next apply.
- The first consumer ships every service with `gcloud run deploy` from its deploy
  workflows and keeps Terraform off the image with `ignore_changes`. gcloud also stamps `client`
  and `client_version` on each deploy.
- Another consumer hardcodes image tags in Terraform, so every release is a Terraform change,
  and the image in state is a release record nobody reviews as one.
- Terraform cannot make `lifecycle` conditional on an input, so the module has to pick one
  ownership model; offering both means two copies of the resource.

## Decision

- The module ignores `client`, `client_version` and `template[0].containers[0].image` after
  creation. `image` stays required (MS-2.4): it seeds the first revision.
- Revisions, image rollouts and traffic splits belong to the deploy pipeline. The module README
  already said so for revisions and traffic.
- Every other template attribute stays Terraform's. A Terraform change to one of them creates a
  revision from the image currently running, not from `var.image`.

## Consequences

- A consumer that sets image tags in Terraform moves them to its deploy pipeline when it adopts
  the module.
- Changing `var.image` after creation does nothing. The README and the variable description say
  so, so nobody expects a Terraform-driven rollout.
- A drift run does not report the image. Which image runs is answered by Cloud Run revisions and
  the deploy workflow's history, not by state.
