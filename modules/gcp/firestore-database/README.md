# gcp/firestore-database

A Firestore database in native mode that nobody can delete by accident, with point-in-time recovery
on and backups you decide explicitly. It follows
[the module standard](../../../docs/spec/module-standard.md).

```hcl
module "ledger" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/firestore-database?ref=gcp-firestore-database-v0.1.0" # x-release-please-version

  context    = local.context # tenant, environment, component, repo from the root
  name       = "ledger"      # database: <tenant>-<environment>-<component>-ledger
  project_id = var.project_id
  location   = var.firestore_location # a region, e.g. us-east1; permanent

  backup_schedules = var.firestore_backup_schedules # required, see "Backups and deleted data"
}
```

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Mode | `FIRESTORE_NATIVE` | none (invariant) |
| Deletion | the API refuses a delete, and Terraform refuses a destroy (`PREVENT`) | `deletion_protection = { enabled = false }` for scratch environments, applied before the destroy; `{ abandon_on_destroy = true }` makes Terraform forget the database and leave it in place |
| Point-in-time recovery | on, 7 days | `point_in_time_recovery = { enabled = false }` |
| Backups | none chosen for you; the input is required | `backup_schedules = { daily = { retention_days }, weekly = { day, retention_days } }`, or `{}` for none. Retention is 1 to 98 days |
| Encryption | Google-managed | `encryption = { kms_key_name = "projects/.../cryptoKeys/..." }`, at creation only |

Security rules, indexes and field expiry (`google_firestore_field`) are the application's, and stay
with it. Pass them `module.<x>.name`. The module enables no API.

## Backups and deleted data

Point-in-time recovery keeps a deleted document readable for 7 days, and a backup keeps it until the
backup expires. If you tell people their data is deleted when they ask, both are part of that
promise. That is why `backup_schedules` has no default: write `{}` or a retention you can stand
behind. After a restore, delete again what people had deleted since the backup was taken.

## Cost shape

You pay for stored data, for each document read, written and deleted, and for egress. Nothing is
reserved, so an idle database costs its storage only. Point-in-time recovery and backups are billed
by the size they hold, and both are bounded: 7 days, and each schedule's `retention_days`. The free
daily quota covers a project's `(default)` database only, not named ones, and never covers
point-in-time recovery or backups.

Growth needs no change to the call. A multi-region `location` costs more and is a residency or
disaster-recovery choice (ADR-0021). `location` is permanent, so that choice means a new database and
an import.

## Adopting an existing database

Set `name_override` to the existing id, `(default)` included, and add a `moved` block (from a raw
resource) or an `import` block. For a database that was made with the provider's defaults plus delete
protection, these inputs plan a move and no change:

```hcl
module "site_db" {
  # source, context, name, project_id, location
  name_override          = "(default)"
  backup_schedules       = {}
  point_in_time_recovery = { enabled = false }
  deletion_protection    = { abandon_on_destroy = true }
}

moved {
  from = google_firestore_database.site
  to   = module.site_db.google_firestore_database.this[0]
}
```

Then drop the last line in its own change. It takes `deletion_policy` from `ABANDON` to `PREVENT`,
which is a Terraform setting only and calls no API. Turning on point-in-time recovery or backups is a
separate decision about your data.

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | API delete protection, `deletion_policy = "PREVENT"`, optional CMEK | CMEK adds a key dependency and a KMS cost, and can only be chosen at creation; it is opt-in |
| Reliability | A region's zones hold every write; point-in-time recovery for 7 days; backups are a decision you cannot skip | Recovery and backups keep deleted documents until they expire |
| Cost optimization | Pay per use; recovery and backup history are both bounded | Point-in-time recovery adds storage cost; it is on because lost data costs more |
| Operational excellence | Name derived from context; one input shape across modules | Firestore takes no labels, so cost is attributed by project |
| Performance | Location is a required input, so data sits where the workload is | A region alone does not survive a regional outage |
| Sustainability | Nothing runs when nothing is asked of it | None |

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.14, < 2.0 |
| google | >= 8.3, < 9.0 |

## Providers

| Name | Version |
| ---- | ------- |
| google | >= 8.3, < 9.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| context | ../../_internal/context | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [google_firestore_backup_schedule.daily](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/firestore_backup_schedule) | resource |
| [google_firestore_backup_schedule.weekly](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/firestore_backup_schedule) | resource |
| [google_firestore_database.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/firestore_database) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| backup_schedules | Scheduled backups: at most one daily and one weekly schedule, each kept retention_days (1 to 98). Required, because a backup keeps documents your application has since deleted: decide it together with what you promise people about deleting their data. {} takes no backups. | ```object({ daily = optional(object({ retention_days = number })) weekly = optional(object({ day = string retention_days = number })) })``` | n/a | yes |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). Firestore databases take no labels, so only the name uses it. | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| location | Firestore location in lower case. Use a region, e.g. us-east1: Firestore replicates across its zones (MS-5.5). A multi-region (nam5, eur3) costs more and is only for a residency requirement or surviving the loss of a region (ADR-0021). Required, and permanent: a database cannot be moved. | `string` | n/a | yes |
| name | Logical name of this database, unique within the component. Kebab-case. The database id is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>. | `string` | n/a | yes |
| project_id | Project that owns the database. Its Firestore API must be enabled. | `string` | n/a | yes |
| deletion_protection | When enabled, the API refuses to delete the database (delete_protection_state) and Terraform refuses to destroy it (deletion_policy PREVENT). abandon_on_destroy = true makes Terraform forget the database instead of refusing, leaving it in place: the provider's own default, so an adopted database can keep it. Disabled, a destroy deletes the database and its data. | ```object({ enabled = optional(bool, true) abandon_on_destroy = optional(bool, false) })``` | `{}` | no |
| enabled | Set false to create nothing. Every output is then null. | `bool` | `true` | no |
| encryption | Customer-managed encryption. Null kms_key_name uses Google-managed keys. Set at creation only: changing it replaces the database. | ```object({ kms_key_name = optional(string) })``` | `{}` | no |
| name_override | Verbatim database id, only for adopting a database that predates the naming convention (ADR-0013), including the project's "(default)" one. Leave null for new databases. | `string` | `null` | no |
| point_in_time_recovery | Point-in-time recovery: reads and restores from any minute of the last 7 days. Off, only the last hour is readable. It keeps deleted documents readable for those 7 days. | ```object({ enabled = optional(bool, true) })``` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| id | Full resource name, projects/<project>/databases/<database>, as an IAM condition takes it. Null when the module is disabled. |
| location | Location of the database. Null when the module is disabled. |
| name | Database id, as a Firestore client or google_firestore_field takes it. Null when the module is disabled. |
<!-- END_TF_DOCS -->
