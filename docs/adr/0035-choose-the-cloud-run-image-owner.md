# ADR-0035: The caller chooses who owns a Cloud Run image; the pipeline stays the default

Status: Accepted
Decided by: proposed by the agent session that extended the module; the maintainer accepts it by
merging this change. Amends ADR-0019

## Context

- ADR-0019 gave the image to the deploy pipeline and expected a consumer that sets image tags in
  Terraform to change its deploys when it adopts the module.
- Two consumers deploy with `terraform apply`. In one, a bot commits the tag it built. In the other,
  the tag is a hash of the source, computed in the root. In both, the change is reviewed, planned and
  applied as one, and a job in the same apply checks the new image before the next service moves to
  it. Moving them to `gcloud run deploy` would lose that order to satisfy a module.
- With the image ignored, their apply would report success and deploy nothing.
- `ignore_changes` accepts no variable. One resource block cannot serve both owners.
- Adopting a live service must not roll out a revision (ADR-0013), and any difference under
  `template` does, labels included.

## Decision

- `image_owner` is `pipeline` (default) or `terraform`.
- `pipeline` keeps the resource at `google_cloud_run_v2_service.this`, unchanged. Nobody who already
  uses the module sees a difference.
- `terraform` uses a second block, `google_cloud_run_v2_service.terraform_image`, with no
  `ignore_changes`. It does not ignore `client` or `client_version` either: with this owner, a stamp
  from gcloud is drift.
- The two blocks are equal except for `count` and `ignore_changes`. `scripts/check_invariants.py`
  fails the gate if anything else differs.
- `revision_labels` replaces the labels on the revision template, and only there. The service keeps
  the standard labels (MS-3.4), which change it in place.
- `gcp/cloud-run-job` makes the same choice: `google_cloud_run_v2_job.this` or `.terraform_image`,
  and `execution_labels` for its execution template.
- `gcp/cloud-run-job` also takes `run_on_apply`: a trigger the provider sends as
  `run_execution_token`, so the apply runs the job and waits for it to succeed. The provider's other
  token, `start_execution_token`, waits only for the start; no consumer needs it, so it is left out.
- `probes.startup.type` can be `tcp`, or `none` to set no probe. The default stays an HTTP check of
  `path_deep`.

## Consequences

- Changing the owner of a live service changes its address. The root needs a `moved` block, which the
  README gives; `tests/image_owner.tftest.hcl` proves it keeps the service. Without it the plan
  shows a destroy, which `deletion_protection` (on by default) refuses. A module cannot carry the
  block itself: Terraform rejects a `moved` whose source is still declared.
- Every change to the service is made twice in `main.tf`. The gate check is what makes that safe.
- A job started by a schedule or by hand loses its token, so the next plan sets it again. Seen on a
  live job: the update succeeds and starts no execution, because one with that name exists.
- The provider treats an omitted startup probe as "keep what is there", so `none` does not remove a
  probe that exists. The variable's description says how to go back to Cloud Run's own check.

## Alternatives

- Two modules. Same duplication, plus a second README, test suite and release.
- One block that reads the live image back through a data source for the pipeline case. The read
  fails before the service exists, and it changes the default path for every current user.
- Dropping `ignore_changes` altogether. Rejected by ADR-0019: the next apply would roll back every
  pipeline deploy.
