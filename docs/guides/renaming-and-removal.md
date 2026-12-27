# Renaming and removing what others read

Applies to anything another repository, service or person reads by name: a module's input or output, a
root's output, a secret, an environment variable, a topic, a metric, a label. A rename is an addition and
a removal, weeks apart. Never do both in one change.

## The four steps

1. **Publish the new name.** Both names work and give the same value. Nothing breaks.
2. **Date the old one.** Where readers will see it, write that it is deprecated, what replaces it, and
   the date it goes. Open the changes that move the readers you know.
3. **Prove nobody reads it.** Waiting is not proof.
   - Search every repository that could use it, archived ones and scripts included. Search for the new
     name in the same way: if that does not find the readers you moved, the search is broken.
   - For a value read at run time, look at reads, not code: audit logs for a secret, subscriptions for a
     topic, dashboards and alerts for a metric. Check that reads are logged at all. Secret Manager logs
     them only when Data Access audit logs are on.
   - Look back further than the slowest reader. A monthly job needs more than a month.
4. **Remove it**, alone in its own change, so it can be reverted alone. Where the platform allows,
   disable first (a secret version, a subscription) and delete a week later.

## In a module

Step 1 for an input, released as an ordinary feature:

```hcl
variable "retention_days" {
  description = "Days to keep old versions. Default 30."
  type        = number
  default     = null
}

variable "keep_days" {
  description = "Deprecated, removed after 2027-03-31: use retention_days."
  type        = number
  default     = null

  validation {
    condition     = var.keep_days == null || var.retention_days == null
    error_message = "Set retention_days or keep_days, not both."
  }
}

locals {
  retention_days = coalesce(var.retention_days, var.keep_days, 30)
}
```

- An attribute inside an object works the same way, and matters more: Terraform silently ignores an
  attribute it does not know, so a caller of a removed one loses the setting without an error.
- An output is simply declared twice.
- A resource's address changes with a `moved` block in the same release. The name of a live resource
  usually cannot change: create the new one, copy, switch the readers, then delete.
- Step 4 is a breaking change. Put `!` in the pull request title (`feat(gcp-gcs-bucket)!: ...`) and the
  migration in its body. The gate fails without it (MS-10.6). Consumers pin a tag, so they break only
  when they upgrade, and they read the changelog then.

## Pinning a value safely

Reading a value from its owner is better than copying it. A copy is acceptable when reading it would tie
two roots together, or when the value must be visible in review. Then the plan has to compare the copy
with the original, and stop if they differ:

```hcl
data "google_project" "shared" {
  project_id = var.shared_project_id

  lifecycle {
    postcondition {
      condition     = self.number == var.shared_project_number
      error_message = "shared_project_number no longer matches shared_project_id. Update the tfvars."
    }
  }
}
```

- Use a `postcondition` or a `precondition`. A `check` block only warns, and the apply goes ahead
  (MS-2.9).
- The value must be known at plan time. If the data source depends on something the same apply changes,
  the comparison happens after the damage.
- If the identity that plans cannot read the original, grant it that read. Do not remove the comparison.
- Write next to the copy who owns the original.
