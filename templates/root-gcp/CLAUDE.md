# CLAUDE.md (Terraform root)

Rules for a coding agent working in this root. The root was copied from the `root-gcp` template of
the module repository, <https://github.com/CatylAI/terraform-modules>. Its standard is
`docs/spec/module-standard.md` there; rules are cited by id (`MS-n.m`).

Each rule names what holds you to it: `scripts/tf.sh` (it exits before Terraform runs), CI, or the
reviewer of your pull request.

1. **Look the need up before you write a `resource` block.** The index lists modules by need:
   <https://github.com/CatylAI/terraform-modules/blob/main/docs/index.md>. Find the row, then read
   that module's README for its defaults, prerequisites and inputs. (review)
2. **Never hand-write a resource a module covers.** Call the module. If its defaults do not fit,
   set its inputs. Do not copy its resources into this root, and do not wrap it in a local module
   that changes its defaults. (review)
3. **Pin every module to its own release tag.** The source has exactly this form:

   ```hcl
   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/<provider>/<name>?ref=<provider>-<name>-vX.Y.Z"
   ```

   `X.Y.Z` is the module's version in `.release-please-manifest.json` of the module repository, and
   the first snippet of the module's README carries the whole line. No ref, a branch, a commit and
   another module's tag are all refused (MS-10.2). (`scripts/tf.sh`: exit 78 on `plan` and `apply`)
4. **When no module fits, stop.** Do not write a local version. Tell the person you work for, and
   draft a request for them to file at <https://github.com/CatylAI/terraform-modules/issues>. Open
   it yourself only when they ask you to. That repository is public, so the request holds:
   - the need in one sentence, worded as an index row would be ("a bucket for uploads")
   - the resource types you would otherwise have written
   - which settings must be safe by default, and which must differ between environments
   - if a module nearly fits, its name and the input it lacks

   It never holds a project id, a hostname, a person's name, an email address, the name of a
   private repository, or pasted plan output. Use `acme` and `example.com` in examples. Whether a
   raw resource may stand in until the module exists is that person's decision, not yours. (review)
5. **Run Terraform only through `scripts/tf.sh <env> <command>`.** Never run `terraform plan` or
   `terraform apply` directly: the script chooses the backend and the variable files, and takes the
   environment from its argument alone (MS-11.2, MS-11.3). `apply` belongs to CI. Do not set
   `TF_BREAK_GLASS` yourself. (`scripts/tf.sh`: exit 64 for a usage error, 78 for an unsafe
   configuration, 77 for an apply outside CI; CI runs the same script)
6. **Environments differ only in `envs/`.** One `main.tf` serves every environment. Do not add
   workspaces or per-environment copies, and never set `environment` in a tfvars file (MS-11.1).
   (`scripts/tf.sh`: exit 78 for `environment` in tfvars; review for the rest)
7. **Adopt an existing resource with a plan that changes nothing.** Follow the "Adopting" section
   of the module's README: a `moved` block from a raw resource already in state, or an `import`
   block for one that is not, and `name_override` where the existing name predates the naming
   convention. Then run `scripts/tf.sh <env> plan` for every environment. Each plan must show
   moves and imports only: `0 to add, 0 to change, 0 to destroy`. If a plan would change or
   replace the resource, set the module's inputs to match what exists. Never accept the diff to get
   the adoption through. Put the plan summary in the pull request. (review)

When the script refuses, read its message: it names the file and the line to write. Fix the cause.
Do not work around the script.
