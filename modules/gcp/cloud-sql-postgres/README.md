# gcp/cloud-sql-postgres

One Cloud SQL for PostgreSQL instance with a private address only, its databases and its IAM
database users. There are no password users: the built-in `postgres` user gets no password, and
every login is an IAM identity. It follows [the module standard](../../../docs/spec/module-standard.md).

```hcl
module "postgres" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/cloud-sql-postgres?ref=gcp-cloud-sql-postgres-v0.1.1" # x-release-please-version

  context    = local.context # tenant, environment, component, repo from the root
  name       = "main"        # instance: <tenant>-<environment>-<component>-main
  project_id = var.project_id
  region     = var.region

  network = {
    id                             = module.network.network_id
    private_services_connection_id = module.network.private_services_connection_id
  }

  databases = { orders = {} }
  iam_users = {
    app      = { member = "serviceAccount:${module.app_sa.email}" }
    migrator = { member = "serviceAccount:${module.migrate_sa.email}", database_roles = ["cloudsqlsuperuser"] }
  }
}

# The instance has no IAM policy of its own: login rights are project roles.
resource "google_project_iam_member" "sql_client" {
  for_each = toset(module.postgres.iam_members)
  project  = var.project_id
  role     = "roles/cloudsql.client"
  member   = each.value
}
# ...and the same for roles/cloudsql.instanceUser.
```

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Version and edition | `POSTGRES_17`, `ENTERPRISE` (set explicitly; the API would pick `ENTERPRISE_PLUS` for 16+) | `database_version`, `edition` |
| Tier | `db-custom-1-3840`, the smallest dedicated-core tier | `tier`; `ENTERPRISE_PLUS` takes `db-perf-optimized-N-*` only |
| Availability | `REGIONAL`: a standby in a second zone with automatic failover (MS-5.5, ADR-0021); needs backups and point-in-time recovery | `availability_type = "ZONAL"` in a non-production root |
| Running | yes | `running = false` to stop an idle non-production instance; storage is still billed |
| Network | private address in `network.id`; no public address; `ENCRYPTED_ONLY` | `network.allocated_ip_range` to pin a reserved range |
| Connections | Auth Proxy or a Cloud SQL connector only | `require_connector = false` to allow direct TLS connections |
| Authentication | `cloudsql.iam_authentication` on; no password users; no `postgres` password | break-glass only: `break_glass_root_password` (ephemeral, write-only) plus `break_glass_version` |
| Users | none | `iam_users = { <key> = { member, database_roles } }` |
| Databases | none | `databases = { <name> = { charset, collation } }`, UTF8 and `en_US.UTF8` by default |
| Backups | daily at 03:00 UTC, 14 retained, point-in-time recovery with 7 days of logs, kept after the instance is deleted | `backup`; turning backups or point-in-time recovery off also needs `ZONAL` |
| Final backup | taken when the instance is deleted, kept 30 days | `final_backup = { retention_days = 90 }`, or `{ enabled = false }` for scratch environments |
| Maintenance | Sunday 04:00 UTC, `stable` track | `maintenance_window` |
| Logging flags | `log_checkpoints`, `log_connections`, `log_disconnections`, `log_lock_waits` on; `log_temp_files = 0` (CIS) | `database_flags`, merged over the defaults |
| pgAudit | `cloudsql.enable_pgaudit = on`, `pgaudit.log = "ddl,role"`: schema and role changes audited | `database_flags = { "pgaudit.log" = "ddl,role,write" }` for more; `{ "cloudsql.enable_pgaudit" = "off" }` to turn it off |
| Query Insights | on, 1024-byte queries, application tags, no client addresses | `query_insights` |
| Disk | 10 GB SSD, autoresize without limit | `disk`; `size_gb` is the initial size only |
| Encryption | Google-managed | `encryption = { kms_key_name = "projects/.../cryptoKeys/..." }` |
| Deletion | protected in Google Cloud and in Terraform state (`PREVENT`); databases `PREVENT` | `deletion_protection = { enabled = false }` for scratch environments |

## IAM users

`iam_users` keys are stable names (MS-2.6). The module derives the Postgres user name from the
member: a service account drops `.gserviceaccount.com` (`orders-app@acme-uat.iam`), a user or group
keeps the full email. `iam_user_names` gives the name a client connects as. With the Auth Proxy,
`--auto-iam-authn` logs in as the proxy's own identity.

`database_roles` replaces the user's roles on every apply. Give `cloudsqlsuperuser` to the identity
that runs migrations, and leave application identities with roles the migrations grant. Removing a
user from the map deletes it; PostgreSQL refuses while that user still owns objects, so reassign
them first.

## Break-glass root password

If IAM authentication is unavailable in an outage, set `break_glass_root_password` from an ephemeral
source and `break_glass_version = 1`, then apply. The value goes to the provider's
write-only `root_password_wo` (google 7.13.0 and later) and is never in plan or state (ADR-0006).
Afterwards, set the password back to null and rotate it by raising the version with a new value, or
leave the version in place: removing the input does not clear the password on the server.

```hcl
ephemeral "google_secret_manager_secret_version" "pg_root" {
  secret = "pg-break-glass"
}

module "postgres" {
  # ...
  break_glass_root_password = ephemeral.google_secret_manager_secret_version.pg_root.secret_data
  break_glass_version       = 1
}
```

## Availability and the SLA

The default is `REGIONAL`: Cloud SQL keeps a synchronous standby in a second zone of the region and
fails over to it automatically (MS-5.5, ADR-0021). Google's Cloud SQL SLA covers only instances
configured for high availability on dedicated cores; single-zone instances and the shared-core tiers
(`db-f1-micro`, `db-g1-small`) are excluded from it, and Google's operational guidelines apply on top.
A non-production root that accepts a zone outage sets `availability_type = "ZONAL"`. A second region
(a cross-region replica) is capacity, not a default, and is not offered by this module yet.

## pgAudit

pgAudit is on by default and logs DDL and role changes (`CREATE`, `ALTER`, `DROP`, `GRANT`, role
changes), the changes an audit asks about, without logging every query. Two steps in the root make
the records visible:

- run `CREATE EXTENSION pgaudit;` once on the instance (for example in the first migration)
- enable Data Access audit logs for Cloud SQL in the project; the records land in
  `cloudaudit.googleapis.com/data_access`

Changing `cloudsql.enable_pgaudit` restarts the instance, so turn it off or on in the maintenance
window.

## Vector and text search

[pgvector](https://docs.cloud.google.com/sql/docs/postgres/extensions) and PostgreSQL's own text
search need no flag or input here. Run `CREATE EXTENSION IF NOT EXISTS vector;` in each database that
uses it, from a migration whose IAM user has the `cloudsqlsuperuser` role. An index is fastest when it
fits in memory, so raise `tier` when the vectors outgrow it.

## Password users

The module creates none. An application that cannot log in with IAM yet needs a `google_sql_user` with
the write-only `password_wo` argument in its root, and `require_connector = false` if it connects
directly.

## Using it with other modules

- **gcp/vpc-network:** pass `network_id` and `private_services_connection_id`. The connection id
  makes Terraform create the instance after the peering exists.
- **gcp/service-account:** pass each account's email as an `iam_users` member, and grant the
  members in `iam_members` `roles/cloudsql.client` and `roles/cloudsql.instanceUser` in the root.
- **Workloads:** use `connection_name` with the Auth Proxy sidecar or a language connector.

## Naming

The instance is `<prefix>-<name>`, where the prefix is `context.name_prefix` or
`<tenant>-<environment>-<component>`, capped at 62 characters by a precondition. Cloud SQL keeps a
deleted instance's name reserved for about a week, so a destroy and re-create under the same name
fails in that window.

## Cost shape

Billed per vCPU and GB of memory per hour, per GB of disk per month, and per GB of backup beyond the
disk size. The default `REGIONAL` runs a standby in a second zone, about 2x the compute and disk cost
of `ZONAL`; that standby is the one capacity reservation the module makes by default (MS-14.2), and
a non-production root sets `availability_type = "ZONAL"` to halve it. `ENTERPRISE_PLUS` costs more per
vCPU. The final backup bills as backup storage for its retention after a deletion. pgAudit's Data
Access logs bill per GB ingested into Cloud Logging. Query Insights and IAM authentication have no
charge of their own.

## Adopting an existing instance

Set `name_override` to the instance name, add `import` blocks for the instance, each database and
each IAM user, and require a plan that shows no changes (ADR-0013). Existing password users stay
outside the module; drop them once every client uses IAM.

```hcl
import {
  to = module.postgres.google_sql_database_instance.this[0]
  id = "projects/acme-prod/instances/legacy-postgres"
}
```

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | Private address only, encrypted connections through the Auth Proxy, IAM logins only, no passwords to leak or rotate, pgAudit records schema and role changes | Every client needs the proxy or a connector and an IAM identity; pgAudit logs need Data Access audit logs on |
| Reliability | `REGIONAL` standby in a second zone, daily backups, point-in-time recovery, backups and a final backup kept after deletion, deletion protection on every surface | The standby doubles compute and disk cost; non-production sets `ZONAL` |
| Cost optimization | Smallest dedicated-core tier, 10 GB autoresizing disk; `ZONAL` available where a zone outage is acceptable | Reliability is bought first: the default pays for a standby; size up `tier` before load, not after |
| Operational excellence | Query Insights on, a fixed maintenance window, names and labels from context | Maintenance restarts the instance in its window |
| Performance | SSD, dedicated vCPU | Shared-core tiers are allowed but carry no SLA |
| Sustainability | Disk grows only as data does | None |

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
| [google_sql_database.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/sql_database) | resource |
| [google_sql_database_instance.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/sql_database_instance) | resource |
| [google_sql_user.iam](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/sql_user) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| name | Logical name of this instance, unique within the component. Kebab-case. The instance is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>. Cloud SQL keeps a deleted instance's name reserved for about a week. | `string` | n/a | yes |
| network | The VPC the instance gets its private address in. id is the network id (gcp/vpc-network's network_id). private_services_connection_id (its output of the same name) orders creation after the peering exists; leave it null only when the peering is managed elsewhere. allocated_ip_range pins the instance to one reserved range by name. The instance has no public address. | ```object({ id = string private_services_connection_id = optional(string) allocated_ip_range = optional(string) })``` | n/a | yes |
| project_id | Project that owns the instance. | `string` | n/a | yes |
| region | Region of the instance, e.g. us-east1. | `string` | n/a | yes |
| availability_type | REGIONAL (the default: a standby in a second zone of the region with automatic failover, about double the compute and disk cost) or ZONAL (one zone, no standby). Two zones are the production default (module-standard MS-5.5, ADR-0021); a non-production root sets ZONAL. REGIONAL needs backup.enabled and backup.point_in_time_recovery. | `string` | `"REGIONAL"` | no |
| backup | Automated daily backups and point-in-time recovery, on by default. start_time is HH:MM UTC. retained_backups counts daily backups (1-365). transaction_log_retention_days is 1-7 (1-35 on ENTERPRISE_PLUS). location stores backups in another region; null keeps the nearest multi-region. Backups are retained after the instance is deleted. | ```object({ enabled = optional(bool, true) start_time = optional(string, "03:00") retained_backups = optional(number, 14) point_in_time_recovery = optional(bool, true) transaction_log_retention_days = optional(number, 7) location = optional(string) })``` | `{}` | no |
| break_glass_root_password | Break-glass only (ADR-0006): a password for the built-in postgres user, passed to the write-only root_password_wo argument (google provider 7.13.0 and later), so it never enters plan or state. Leave null in normal operation: logins are IAM users. Set it from an ephemeral source (an ephemeral Secret Manager read) for an outage where IAM authentication is unavailable, apply, then set it back to null and rotate. Changing the value takes effect only when break_glass_version changes. | `string` | `null` | no |
| break_glass_version | Version of break_glass_root_password. Increase it to make Cloud SQL apply a new value; the provider cannot see the write-only value change. Null when no break-glass password is set. | `number` | `null` | no |
| database_flags | PostgreSQL flags, by flag name, merged over the defaults: log_checkpoints, log_connections, log_disconnections and log_lock_waits on, log_temp_files 0 (log every temporary file), and pgAudit on (cloudsql.enable_pgaudit on, pgaudit.log ddl,role: schema and role changes are audited, ordinary reads and writes are not). Set cloudsql.enable_pgaudit to off to turn pgAudit off; pgaudit.log can then not be set. Changing cloudsql.enable_pgaudit restarts the instance. cloudsql.iam_authentication is always on and cannot be set here. | `map(string)` | `{}` | no |
| database_version | PostgreSQL major version, POSTGRES_14 to POSTGRES_18. | `string` | `"POSTGRES_17"` | no |
| databases | Databases to create, keyed by database name. | ```map(object({ charset = optional(string, "UTF8") collation = optional(string, "en_US.UTF8") }))``` | `{}` | no |
| deletion_protection | When enabled, the instance is protected in Google Cloud (every surface, not only Terraform) and in Terraform state (deletion_policy PREVENT), and databases are deletion-protected too. | ```object({ enabled = optional(bool, true) })``` | `{}` | no |
| disk | Data disk. size_gb is the initial size; with autoresize on (the default) Cloud SQL grows it and the module ignores later drift, so raising size_gb does not resize a running instance. autoresize_limit_gb 0 means no limit. | ```object({ type = optional(string, "PD_SSD") size_gb = optional(number, 10) autoresize = optional(bool, true) autoresize_limit_gb = optional(number, 0) })``` | `{}` | no |
| edition | ENTERPRISE, or ENTERPRISE_PLUS (perf-optimized tiers only, higher SLA and cost). Set explicitly because the API defaults POSTGRES_16 and later to ENTERPRISE_PLUS. | `string` | `"ENTERPRISE"` | no |
| enabled | Set false to create nothing. Every output is then null or empty. | `bool` | `true` | no |
| encryption | Customer-managed encryption: the Cloud KMS key the instance is encrypted with, in the instance's region. Null uses Google-managed keys. The Cloud SQL service agent needs encrypter/decrypter on the key first. | ```object({ kms_key_name = optional(string) })``` | `{}` | no |
| final_backup | A last backup Cloud SQL takes when the instance is deleted, kept for retention_days (1-365) after the deletion, so a mistaken delete is recoverable even if the daily backups are gone. | ```object({ enabled = optional(bool, true) retention_days = optional(number, 30) })``` | `{}` | no |
| iam_users | IAM database users, keyed by a stable name (MS-2.6). member is serviceAccount:, user: or group:<email>. database_roles grants Cloud SQL or custom roles, e.g. cloudsqlsuperuser for a migration identity; roles not listed are revoked. The module creates no built-in (password) users and sets no postgres password. Members also need roles/cloudsql.client and roles/cloudsql.instanceUser on the project, granted by the root (iam_members output). | ```map(object({ member = string database_roles = optional(list(string), []) }))``` | `{}` | no |
| maintenance_window | When Google may restart the instance for updates: day 1-7 (Monday is 1), hour 0-23 UTC, and update_track canary, stable or week5. | ```object({ day = optional(number, 7) hour = optional(number, 4) update_track = optional(string, "stable") })``` | `{}` | no |
| name_override | Verbatim instance name, only for adopting an instance that predates the naming convention (ADR-0013). Leave null for new instances. | `string` | `null` | no |
| query_insights | Query Insights: query plans and latency by query. Client addresses are not recorded by default. | ```object({ enabled = optional(bool, true) query_string_length = optional(number, 1024) record_application_tags = optional(bool, true) record_client_address = optional(bool, false) })``` | `{}` | no |
| require_connector | When true, the instance accepts connections only through the Cloud SQL Auth Proxy or a Cloud SQL connector, which carry IAM authentication. Direct connections are rejected. | `bool` | `true` | no |
| running | Set false to stop the instance (activation policy NEVER), for a non-production database that is idle. Storage, backups and any reserved address are still billed, and nothing can connect until it is true again. | `bool` | `true` | no |
| tier | Machine type. The default, db-custom-1-3840 (1 dedicated vCPU, 3.75 GB), is the smallest dedicated-core tier. The Cloud SQL SLA covers only instances with high availability (availability_type REGIONAL) on dedicated cores; shared-core tiers (db-f1-micro, db-g1-small) and single-zone instances are excluded, so a ZONAL instance has no SLA whatever its tier. ENTERPRISE_PLUS takes db-perf-optimized-N-* tiers only. | `string` | `"db-custom-1-3840"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| connection_name | Connection name, <project>:<region>:<instance>, for the Cloud SQL Auth Proxy and connectors. Null when the module is disabled. |
| database_names | Names of the databases created. Empty when the module is disabled. |
| iam_members | Members of var.iam_users, sorted, for the root to grant roles/cloudsql.client and roles/cloudsql.instanceUser on the project. Empty when the module is disabled. |
| iam_user_names | Postgres user name of each IAM user, keyed like var.iam_users: what a client passes as the user when connecting. Empty when the module is disabled. |
| instance_name | Instance name. Null when the module is disabled. |
| private_ip_address | Private IPv4 address of the instance. Null when the module is disabled. |
| self_link | Instance self link. Null when the module is disabled. |
<!-- END_TF_DOCS -->
