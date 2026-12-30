# templates/root-gcp

The consumer root template (module-standard MS-11, ADR-0003). Copy this directory into a repo as
`terraform/<component>/`, then:

1. Set `envs/common.tfvars`: your organisation's `allowed_tenants`, plus tenant, component and
   repo.
2. Write one `envs/<env>.tfvars` and one `envs/<env>.gcs.tfbackend` per environment. The backend
   prefix is `<repo>/<component>/<env>`.
3. Give the stack its own service account, scoped by IAM condition to its state prefix.
4. Replace the example module call in `main.tf`. For a service that answers requests, uncomment the
   dashboard below it and choose an objective with
   [the guide](https://github.com/CatylAI/terraform-modules/blob/main/docs/guides/slo-and-error-budgets.md). Commit `.terraform.lock.hcl` after the first
   `init`.
5. Keep `CLAUDE.md` in the copy. It is the rules a coding agent follows in the root: look the need
   up in the [module index](https://github.com/CatylAI/terraform-modules/blob/main/docs/index.md)
   before writing a `resource` block, pin modules by release tag, go through `scripts/tf.sh`, and
   ask for a module when none fits. If the repository already has a `CLAUDE.md` above this
   directory, leave this one where it is: the nearest file applies to the root. `cp -R` copies it;
   a copy that names files one by one must name it.

Always go through the script:

```bash
scripts/tf.sh uat plan                       # writes uat.tfplan
scripts/tf.sh uat plan -detailed-exitcode    # exit 0 no changes, 2 changes, 1 error
scripts/tf.sh uat apply                      # CI only; TF_BREAK_GLASS=1 for a recorded exception
scripts/tf.sh uat apply ci.tfplan            # apply a named plan file
```

| Exit | Meaning |
|---|---|
| 0, 1, 2 | Terraform's own (2 = changes, with `-detailed-exitcode`) |
| 64 | Usage: unknown environment, a missing envs file, an unknown command |
| 78 | Unsafe configuration: refused before Terraform runs |
| 77 | Apply refused: outside CI, or no saved plan |

`TF_BACKEND_IMPERSONATE_SA` overrides the backend's service account. CI sets it to the stack's
own service account.

`tf.sh` refuses to run when:

- a local `terraform.tfstate` exists (a partial backend fell back to local state)
- the backend prefix does not end in `/<env>`
- `environment` is set in a tfvars file
- on `plan` or `apply`, a module from the module repository is not pinned to its own release tag,
  `//modules/<provider>/<name>?ref=<provider>-<name>-vX.Y.Z`. No ref, a branch, a commit and another
  module's tag are all refused, and the message gives the line to write. Relative paths, registries
  and other repositories are not checked.
- `apply` is run outside CI without the break-glass variable

Overrides layer as `common.tfvars`, then `<env>.tfvars`. The later file replaces a whole
variable, not nested keys. So keep root variables small, as `uploads_bucket` is here, and let the
module's optional attributes carry the defaults.

To see how far an existing root is from the modules, run the audit from a checkout of the module
repository: `python3 scripts/audit_root.py <path to this root>`. It lists the resources a module
already covers and the module calls that are unpinned or behind, and changes nothing. Its columns
and its limits are in
[Auditing a root](https://github.com/CatylAI/terraform-modules/blob/main/docs/guides/auditing-a-root.md).
