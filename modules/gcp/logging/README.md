# gcp/logging

What a project does with its logs: how long it keeps them, what is not worth storing, which entries
need a bucket of their own, and which become metrics to alert on. It follows
[the module standard](../../../docs/spec/module-standard.md).

```hcl
module "logging" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/logging?ref=gcp-logging-v0.1.1" # x-release-please-version

  context    = local.context # tenant, environment, component, repo from the root
  name       = "logs"
  project_id = var.project_id

  exclusions = {
    health-checks = {
      description = "Answered probes say nothing the uptime check does not."
      filter      = "httpRequest.requestUrl=~\"/(healthz|readyz)$\" AND httpRequest.status=200"
    }
  }
  metrics = {
    payment_refused = {
      description = "Payments the provider refused."
      filter      = "resource.type=\"cloud_run_revision\" AND jsonPayload.event=\"payment.refused\""
      labels      = { reason = "EXTRACT(jsonPayload.reason)" }
    }
  }
}
```

## Prerequisites

Enable `logging.googleapis.com` in the project, in its root (for example through
`gcp/project-services`). For a bucket with its own key, first grant the project's Cloud Logging service
account the use of that key. One root owns a project's logging: its retention and exclusions apply to
everything in the project.

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Retention of `_Default` | left as it is: 30 days, unless someone changed it | `default_retention_days` |
| Deletion protection | on for every bucket made here | `deletion_protection = { enabled = false }` |
| Exclusions | none; those you add still keep warnings and errors | `exclusions` |
| Extra buckets | none; those you add take their entries out of `_Default` | `buckets`, `exclusive = false` to keep both |
| Bucket location | global | `buckets.<key>.location`; it cannot be changed later |
| Metrics | none | `metrics` |

Google keeps admin activity logs for 400 days in the `_Required` bucket. Nothing here can change that.

## Logs that can be used

Cloud Logging reads certain fields of a JSON line. Without them, every line is of severity `DEFAULT`,
filters on severity match nothing, and logs do not join their trace:

- `severity`: `INFO`, `WARNING`, `ERROR`. A field named `level` is not read.
- `message`: the text shown in a list.
- `logging.googleapis.com/trace` and `logging.googleapis.com/spanId`: links to the trace.
- `httpRequest`: an object, when the line describes a request.

An exclusion keeps `severity>=WARNING`, so a service that does not set `severity` has its errors dropped
with the rest. Check that before adding one.

Leave personal data, tokens and message bodies out of the line in the service. Nothing here removes them.

## Metrics from logs

- They count from the moment they are created, not backwards.
- They count excluded entries too, so noise can be dropped and still be counted.
- **Match a field the service sets itself.** A word that a caller can put in a URL or a header lets
  anyone set off the alert.
- Pass `metric_promql_names` to `grafana/service` (`log_events`) or to an alert in `gcp/monitoring`.
  Queries must name the resource: `{monitored_resource="cloud_run_revision"}`.
- Until the first matching line there is no series. Alert with `> 0`, where silence is healthy.

## Naming

Buckets, sinks and exclusions are named `<prefix>-<name>-<key>`, where the prefix is
`context.name_prefix` or `<tenant>-<environment>-<component>`. Metrics keep their key as their name.
None of them can carry labels.

## Cost shape

Google bills a log line by size, once for each bucket that stores it, with a monthly allowance for each
project. A line that matches two buckets is billed twice, so keep their filters apart. Keeping it longer than 30 days costs extra, by size and month. Excluded lines are free. Metrics
from logs are billed by volume, so every label multiplies their cost. Current prices are in
[Cloud Observability pricing](https://cloud.google.com/products/observability/pricing).

## Adopting existing logging

Import buckets, sinks and metrics, and require a plan that changes nothing but names you chose to change
(ADR-0013). Import `_Default` too before setting `default_retention_days`. Without the import Terraform
takes the bucket over and the plan shows a new resource, not the retention it is about to shorten.

```hcl
import {
  to = module.logging.google_logging_project_bucket_config.default[0]
  id = "projects/acme-prod/locations/global/buckets/_Default"
}

import {
  to = module.logging.google_logging_metric.this["payment_refused"]
  id = "payment_refused"
}
```

**Lowering the retention hides older logs at once, and deletes them after 7 days.** Raise it again within
that time to get them back. A bucket made here can only be removed after `deletion_protection` is turned
off and applied, and Google keeps it for 7 days more. Removing `_Default` from the code leaves the bucket
as it is.

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | Labels that look like ids or personal data fail the plan; a bucket can have its own key and location | The check knows names, not contents |
| Reliability | An exclusion cannot drop a warning or an error; buckets resist deletion | A noisy warning has to be fixed in the service |
| Cost optimization | A stated retention for every bucket, moved entries stored once, noise dropped before it is billed | Dropped lines cannot be recovered |
| Operational excellence | Every exclusion, bucket and metric says why it exists | A little more to write |
| Performance | Metrics instead of log searches for alerts | They start counting when created |
| Sustainability | Bounded retention for every bucket made here | None |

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
| [google_logging_metric.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/logging_metric) | resource |
| [google_logging_project_bucket_config.default](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/logging_project_bucket_config) | resource |
| [google_logging_project_bucket_config.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/logging_project_bucket_config) | resource |
| [google_logging_project_exclusion.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/logging_project_exclusion) | resource |
| [google_logging_project_sink.bucket](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/logging_project_sink) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| name | Logical name of this set, unique within the component. Kebab-case. Buckets, sinks and exclusions are named <prefix>-<name>-<key>, where prefix is context.name_prefix or <tenant>-<environment>-<component>. | `string` | n/a | yes |
| project_id | Project whose logs this configures. One root owns a project's logging: retention and exclusions apply to all of it. | `string` | n/a | yes |
| buckets | Log buckets for entries that need their own retention, keyed by a stable name (MS-2.6). Each gets a sink that copies the entries matching filter into it:   retention_days   1 to 3650   location         region, or global (default); it cannot be changed later   exclusive        true (default) also keeps those entries out of _Default, so they are not stored                    there too. An entry that matches two buckets is stored, and billed, in both   analytics        true allows SQL queries on it; it cannot be turned off again   kms_key_name     customer-managed key, only in a region | ```map(object({ filter = string description = string retention_days = number location = optional(string, "global") exclusive = optional(bool, true) analytics = optional(bool, false) kms_key_name = optional(string) }))``` | `{}` | no |
| default_retention_days | How long the project's _Default bucket keeps logs, 1 to 3650 days. Null (the default) leaves the bucket as it is, which is 30 days unless someone changed it. Terraform takes the bucket over without showing its present retention, so look that up before setting a lower one: older logs are lost. | `number` | `null` | no |
| deletion_protection | When enabled, Terraform refuses to destroy a bucket made by buckets, or to replace one to change its location (deletion_policy PREVENT). Destroying a bucket destroys its logs. | ```object({ enabled = optional(bool, true) })``` | `{}` | no |
| enabled | Set false to create nothing. Every output is then null or empty. | `bool` | `true` | no |
| exclusions | Log entries not worth storing, keyed by a stable name (MS-2.6). filter is a Cloud Logging query, and percent the share to drop (default 100): 90 keeps one line in ten. Entries of severity WARNING and above are always kept. Log-based metrics still count what is dropped here. The key moved-<bucket> is taken for each exclusive bucket. | ```map(object({ filter = string description = string percent = optional(number, 100) }))``` | `{}` | no |
| metrics | Metrics counted from log lines, keyed by the metric's name: lowercase words joined by underscores.   filter           Cloud Logging query for the lines to count. Match a field the service sets itself:                    a word a caller can put in a URL lets anyone set off the alert   labels           label name to extractor, such as EXTRACT(jsonPayload.outcome)   value_extractor  measures a number in the line instead of counting lines; unit names it Every combination of label values is a series that is stored and billed. A label must have a small, known set of values, never an id. | ```map(object({ filter = string description = string labels = optional(map(string), {}) value_extractor = optional(string) unit = optional(string, "1") }))``` | `{}` | no |
| name_override | Verbatim name prefix, only for adopting resources that predate the naming convention (ADR-0013). Leave null for new ones. | `string` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| bucket_ids | Full id of each log bucket, by buckets key. |
| metric_promql_names | Name of each metric in PromQL, by metrics key, for grafana/service's log_events and gcp/monitoring's alerts. Add monitored_resource, such as {monitored_resource="cloud_run_revision"}: Google refuses the query without it. For a metric with a value_extractor, append _bucket, _count or _sum. |
| sink_names | Sink names, by buckets key, for grafana/platform's log_sinks. |
<!-- END_TF_DOCS -->
