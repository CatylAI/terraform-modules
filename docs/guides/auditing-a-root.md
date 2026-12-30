# Auditing a root

`scripts/audit_root.py` reads an existing Terraform root and says how far it is from the modules:
which of its hand-written resources a module here already manages, which module calls are unpinned
or behind, and which root rules it breaks. It reads files only. It never runs Terraform, never
touches state and changes nothing.

It is an audit, not a gate. `scripts/tf.sh` is what refuses an unpinned module before a plan
(MS-10.2); this script is for planning a migration and for counting adoption.

## Running it

The script lives in this repository and takes the root's path, so check both out side by side:

```bash
git clone https://github.com/CatylAI/terraform-modules.git
git -C terraform-modules pull    # the audit compares with this checkout's releases

python3 terraform-modules/scripts/audit_root.py path/to/terraform/component
python3 terraform-modules/scripts/audit_root.py path/to/terraform/component --json
python3 terraform-modules/scripts/audit_root.py path/to/terraform/component --strict
```

The path is the root's own directory, the one that holds `main.tf` and `envs/`. The script needs
Python 3.9 or later and nothing else.

| Exit | Meaning |
|---|---|
| 0 | The audit ran. It may have findings. |
| 1 | Only with `--strict`: the audit ran and has at least one finding. |
| 2 | The audit could not run: the path is not a directory, or the arguments are wrong. |

Use `--strict` in a pipeline that should fail on findings. Without it the exit code says nothing
about the root.

## What the tables mean

### Resources written in the root

One row for each `resource` block in the root's `.tf` files, including local modules under the
root.

| Column | Meaning |
|---|---|
| LOCATION | File and line of the block, relative to the root |
| RESOURCE | `<type>.<name>` as written |
| MODULE | Every module here that manages that resource type, or `-` when none does |

A row with a module is a finding: the resource is a candidate to move into that module. A row with
`-` is not a finding. No module covers it, so it stays, or it is a module to ask for.

Under the table, each module named is listed once with the `source` line to write, pinned to its
current release, and a link to the "Adopting" section of its README. Adoption is a `moved` or
`import` block and a plan that changes nothing.

The map from resource type to module is rebuilt on every run from the modules' own `resource`
blocks, following the `_internal` modules they call. Nobody keeps a list.

### Module calls

One row for each `module` block.

| Column | Meaning |
|---|---|
| LOCATION | File and line of the block |
| CALL | `module.<name>` as written |
| MODULE | `<provider>/<name>` when the source is this repository, else `-` |
| PINNED | The version in the source's `ref`, when the ref is the module's own release tag |
| CURRENT | The module's release in `.release-please-manifest.json` of the checkout the script runs from |
| STATUS | See below |

| Status | Finding | Meaning |
|---|---|---|
| `current` | no | Pinned to the module's current release |
| `behind` | yes | Pinned to an older release of the module |
| `unpinned` | yes | No ref, a branch, a commit, or another module's tag. `tf.sh` refuses these |
| `unknown-module` | yes | The source names a module path this repository does not release |
| `ahead` | no | Pinned to a release newer than the manifest read. Update the modules checkout |
| `local` | no | A relative path. Its resources are in the resources table |
| `external` | no | A registry or another repository. Its resources are not read |
| `unreadable` | no | The source is missing or not a plain string, so nothing can be said about it |

A line under the table gives the reason for each row that needs one and, for `behind` and
`unpinned`, the `source` line to write.

### Root rules

The rules of the standard that a directory listing can show. A failed rule is a finding.

| Rule | Check |
|---|---|
| MS-11.3 | `scripts/tf.sh` exists |
| MS-7.2 | `.terraform-version` exists, and is tracked by git when the root is in a work tree |
| MS-7.2 | `.terraform.lock.hcl` exists, and is tracked by git when the root is in a work tree |
| MS-11.2 | No `envs/*.tfvars` file sets `environment` |

Run on `templates/root-gcp` itself, the lock file check fails: the template has none, because a
root commits its own after the first `init`.

## The JSON form

`--json` prints one object and nothing else. `schema_version` is `1`. A field is added without
changing it; a field renamed, removed or given another meaning raises it.

```json
{
  "schema_version": 1,
  "root": "path/to/terraform/component",
  "modules_repository": "github.com/CatylAI/terraform-modules",
  "resources": [
    {
      "file": "main.tf",
      "line": 12,
      "type": "google_storage_bucket",
      "name": "uploads",
      "covered": true,
      "modules": [
        {
          "module": "gcp/gcs-bucket",
          "source": "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/gcs-bucket?ref=gcp-gcs-bucket-vX.Y.Z",
          "adoption": "https://github.com/CatylAI/terraform-modules/tree/main/modules/gcp/gcs-bucket#adopting-an-existing-bucket"
        }
      ]
    }
  ],
  "module_calls": [
    {
      "file": "main.tf",
      "line": 3,
      "name": "events",
      "source": "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/pubsub-topic?ref=main",
      "module": "gcp/pubsub-topic",
      "ref": "main",
      "pinned_version": null,
      "current_version": "X.Y.Z",
      "status": "unpinned",
      "reason": "a branch or another ref, not the module's release tag",
      "fix": "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/pubsub-topic?ref=gcp-pubsub-topic-vX.Y.Z"
    }
  ],
  "root_rules": [
    { "rule": "MS-11.3", "check": "scripts/tf.sh is the entry point", "ok": true, "detail": "present" }
  ],
  "summary": {
    "resources": 1,
    "resources_covered": 1,
    "resources_uncovered": 0,
    "module_calls": 1,
    "module_calls_unpinned": 1,
    "module_calls_behind": 0,
    "module_calls_unknown": 0,
    "root_rules_failed": 0,
    "findings": 2
  }
}
```

`vX.Y.Z` stands here for a real version; the script prints the number. Lists are in file and line
order. `source`, `module`, `ref`, `pinned_version`, `current_version` and `fix` are `null` when
there is nothing to say. `findings` is `resources_covered` plus the unpinned, behind and unknown
calls plus `root_rules_failed`.

To count adoption across roots, use `summary`: `resources_covered` is what is left to move, and
`module_calls` less the unpinned, behind and unknown ones is what is already on a current release.

## Limits

The script reads text. It does not evaluate Terraform, so:

- **A match is by resource type, not by purpose.** A module that declares a type manages it for its
  own ends. `google_project_iam_member` is declared by the service account module for the account's
  own roles; a grant written in a root for another reason shows as covered all the same. Read the
  module's README before you treat a row as work to do.
- **Several modules can declare one type.** The table names all of them and does not choose.
- **Resources inside third-party modules are not seen.** A registry module or another repository's
  module is one `external` row, whatever it creates. Only a plan or the state shows those.
- **A source that is not a plain string is not read.** Terraform itself requires a literal, but a
  generated or templated root may not have one on disk. The call is listed as `unreadable`.
- **`.tf` files only.** `.tf.json` files are not read, and neither is anything under `.terraform/`.
- **`count` and `for_each` are not expanded.** One block is one row, however many resources it
  makes, and a block that is switched off still shows.
- **The state is not read.** A resource in state with no block left, and a block never applied, look
  the same as any other.
- **Current means this checkout.** The current release is the manifest beside the script. An old
  checkout reports old versions, and calls it has not heard of as `ahead`.
- **Committed means tracked by git.** Outside a git work tree the two file checks only say that the
  file is present.
- **The root rules are the visible ones.** Whether the state prefix, the service account and the
  labels follow MS-11.4 and MS-11.5 is not checked.
