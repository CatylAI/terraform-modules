# gcp/bigquery-dataset

One BigQuery dataset with bounded partition retention and additive IAM access bindings. It follows
[the module standard](../../../docs/spec/module-standard.md).

```hcl
module "billing" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/bigquery-dataset?ref=gcp-bigquery-dataset-v0.1.0" # x-release-please-version

  context    = local.context # tenant, environment, component, repo from the root
  name       = "export"      # dataset ID: <tenant>_<environment>_<component>_export
  project_id = var.project_id
  location   = "US" # multi-region only because the billing export backfills history into US or EU

  # Tables are kept by default; drop daily partitions after two years.
  retention = { partition_expiration_days = 730 }

  access = {
    read = { role = "roles/bigquery.dataViewer", members = { agent = module.agent_sa.member } }
  }
}
```

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Dataset ID | `<prefix>_<name>`, hyphens turned into underscores | `name_override` to adopt an existing dataset |
| Location | required; a region such as `us-east1` is the normal choice | `location = "US"` or `"EU"` only when something needs a multi-region, such as a billing export (ADR-0021) |
| Partition expiration | 400 days (MS-14.3) | `retention.partition_expiration_days`; `0` turns it off |
| Table expiration | off: a table is live current-state data (MS-14.3) | `retention.table_expiration_days = <days>` for scratch or staging tables; a partitioned table ignores it unless `partition_expiration_days = 0` |
| Time travel | 168 hours, the most recovery | `time_travel_hours` (48 to 168, steps of 24) |
| Storage billing | the project default | `storage_billing_model = "PHYSICAL"` for compressed-bytes billing |
| Access | nobody; public principals rejected | `access = { <binding> = { role, members = { <name> = <member> } } }`; roles: dataViewer, dataEditor, dataOwner, metadataViewer |
| Encryption | Google-managed | `encryption = { kms_key_name = "projects/.../cryptoKeys/..." }` |
| Deletion | `deletion_policy = "PREVENT"`; destroy never deletes tables | `deletion_protection = { enabled = false }` for scratch environments; tables must still be removed first |

Expiration set on the dataset applies to tables created after it is set. Existing tables keep
theirs.

## Billing export

Cloud Billing export is a billing-account setting, not a Terraform resource: create the dataset
with this module, then in **Billing → Billing export → BigQuery export** pick the project and the
`dataset_id` output. The export writes through Google's own service account and grants it access
itself; access bindings here are additive IAM members, so they never remove that grant. A billing export is
the one common case for a multi-region: choose `US` or `EU` to have the export backfill history from
before the dataset existed. Every other dataset belongs in a region.

## Access

Each member of each binding is one `google_bigquery_dataset_iam_member`, keyed by the names in
`access` (MS-2.6), so a principal created in the same apply can be granted and grants made outside
the module are kept. IAM bindings and authorized views do not mix: an IAM binding removes authorized
view permissions from the dataset, so authorized views are out of scope.

## Cost shape

Billed per GB stored per month (logical or physical bytes by `storage_billing_model`, with
long-term storage at about half price after 90 days unchanged) and per TB scanned by queries.
Partition expiration bounds the stored bytes of partitioned tables; unpartitioned tables are kept
until deleted, so their size is the caller's to watch (or bound with `retention.table_expiration_days`).
Time travel adds up to seven days of changed data under physical billing. A regional location costs
the same as or less than a multi-region per GB.

## Adopting an existing dataset

Set `name_override` to the dataset ID, add an `import` block for the dataset and each access
binding, and require a plan that shows no changes (ADR-0013).

```hcl
import {
  to = module.billing.google_bigquery_dataset.this[0]
  id = "projects/acme-prod/datasets/legacy_billing_export"
}
```

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | No access granted, public principals rejected, additive bindings only, optional CMEK | Every reader is a deliberate binding |
| Reliability | Deletion protection, destroy refuses while tables exist, tables never expire by default, seven days of time travel; BigQuery stores a regional dataset across zones of its region | Teardown takes a tfvars change and emptying the dataset |
| Cost optimization | Partitions expire after 400 days unless a root opts out; regional location | Unpartitioned tables are kept, so their growth is not bounded by default |
| Operational excellence | ID and labels derived from context; ID output ready for the billing export setting | Dataset IDs use underscores, unlike other resource names |
| Performance | Location chosen per dataset, regional by default in the examples | Location cannot change after creation |
| Sustainability | Expired partitions are removed, not kept | Live tables are kept until the caller deletes them |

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
| [google_bigquery_dataset.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/bigquery_dataset) | resource |
| [google_bigquery_dataset_iam_member.access](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/bigquery_dataset_iam_member) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| location | Where the data lives: a region such as us-east1, the normal choice, or a multi-region (US, EU). A multi-region is capacity, not a default (ADR-0021): use it only when something needs it, such as a billing export that must backfill history from before the dataset existed, which only US and EU receive. Fixed at creation; changing it replaces the dataset. | `string` | n/a | yes |
| name | Logical name of this dataset, unique within the component. Kebab-case. The dataset ID is <prefix>_<name> with hyphens turned into underscores (BigQuery IDs allow letters, digits and underscores only), where prefix is context.name_prefix or <tenant>-<environment>-<component>. | `string` | n/a | yes |
| project_id | Project that owns the dataset. | `string` | n/a | yes |
| access | Principals granted a BigQuery role on this dataset, keyed by a stable binding name. role is one of roles/bigquery.dataViewer (read tables), roles/bigquery.dataEditor (read and write tables), roles/bigquery.dataOwner (manage tables and access) or roles/bigquery.metadataViewer (list tables and schemas). Members are a map keyed by a stable member name, so a principal created in the same apply can be granted; each is an additive IAM binding, so grants made outside the module (such as the billing export's writer) are kept. Nobody is granted anything by default. Public principals are rejected. Authorized views are not supported: IAM bindings replace them. | ```map(object({ role = string members = map(string) }))``` | `{}` | no |
| deletion_protection | When enabled, Terraform refuses to destroy the dataset (deletion_policy PREVENT). Either way, destroy fails while the dataset holds tables: the module never deletes contents. | ```object({ enabled = optional(bool, true) })``` | `{}` | no |
| description | Dataset description shown in the console. | `string` | `null` | no |
| enabled | Set false to create nothing. Every output is then null or empty. | `bool` | `true` | no |
| encryption | Customer-managed encryption: the Cloud KMS key new tables are encrypted with, in the dataset's location. Null uses Google-managed keys. The BigQuery service agent needs encrypter/decrypter on the key first. | ```object({ kms_key_name = optional(string) })``` | `{}` | no |
| name_override | Verbatim dataset ID, only for adopting a dataset that predates the naming convention (ADR-0013). Leave null for new datasets. | `string` | `null` | no |
| retention | How long data lives (MS-14.3). partition_expiration_days drops each partition of a partitioned table that many days after its partition date; it defaults to 400 days, a little over a year of history, and 0 turns it off as an explicit override. table_expiration_days drops each new table that many days after it is created; it defaults to 0 (off), because a table is live current-state data that MS-14.3 never expires by default. Set it above 0 for scratch or staging tables. BigQuery ignores it for a partitioned table while partition_expiration_days is above 0: only the partitions then expire, so for partitioned scratch tables set partition_expiration_days to the shorter time, or to 0 to have the whole table dropped. Set at the dataset, these apply to tables created afterwards. | ```object({ partition_expiration_days = optional(number, 400) table_expiration_days = optional(number, 0) })``` | `{}` | no |
| storage_billing_model | LOGICAL (billed on uncompressed bytes, time travel included) or PHYSICAL (billed on compressed bytes, time travel and fail-safe billed separately). Null keeps the project default. | `string` | `null` | no |
| time_travel_hours | How far back deleted or changed data can be recovered with time travel, 48 to 168 hours, in steps of 24. Default 168 (seven days), the most recovery. | `number` | `168` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| dataset_id | Dataset ID, the name tables and queries use (<prefix>_<name>, underscores). Null when the module is disabled. |
| id | Dataset resource id, projects/<project>/datasets/<dataset_id>. Null when the module is disabled. |
| self_link | Dataset self link. Null when the module is disabled. |
<!-- END_TF_DOCS -->
