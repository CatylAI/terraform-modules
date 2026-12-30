# gcp/pubsub-topic

One Pub/Sub topic, its pull subscriptions, a dead-letter topic that keeps what cannot be
delivered, and the bindings that let named principals publish or subscribe. It follows
[the module standard](../../../docs/spec/module-standard.md).

```hcl
module "tasks" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/pubsub-topic?ref=gcp-pubsub-topic-v0.2.1" # x-release-please-version

  context    = local.context # tenant, environment, component, repo from the root
  name       = "tasks"       # topic: <tenant>-<environment>-<component>-tasks
  project_id = var.project_id

  publishers = { webhook = module.webhook_sa.member }

  subscriptions = {
    workers = {
      ack_deadline_seconds = 600
      subscribers          = { worker = module.worker_sa.member }
    }
  }
}
```

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Subscriptions | none | `subscriptions = { <key> = { ... } }`, named `<topic>-<key>`; pull unless `push` is set |
| Push | off; when set, every request carries an OIDC token | `push = { endpoint, service_account_email, audience }` inside a subscription; `endpoint` must be https. Unauthenticated push is not offered |
| Backlog retention | 7 days of unacknowledged messages; acknowledged messages are not kept | `message_retention_days` (1-31), `retain_acked_messages = true` for replay |
| Idle expiry | never, so a quiet week cannot delete the queue | `expire_after_idle_days = 90` |
| Ack deadline | 60 seconds | `ack_deadline_seconds` (10-600) |
| Redelivery | backoff from 10 to 600 seconds | `minimum_backoff_seconds`, `maximum_backoff_seconds` |
| Dead lettering | on: after 5 delivery attempts a message moves to `<topic>-dead-letter`, whose subscription keeps it 7 days | `max_delivery_attempts` (5-100) per subscription; `dead_letter = { retention_days = 14 }`; `dead_letter = { enabled = false }` to turn it off |
| Ordering, exactly-once | off | `enable_message_ordering`, `enable_exactly_once_delivery` |
| Encryption | Google-managed | `encryption = { kms_key_name = "projects/.../cryptoKeys/..." }`, used for both topics |
| Residency | none: Pub/Sub stores messages in any region, subject to organisation policy | `message_storage_policy = { allowed_persistence_regions = ["us-east1"] }`, applied to both topics; `enforce_in_transit = true` also refuses publish and subscribe calls from other regions |
| Publish | nobody | `publishers = { <name> = "<member>" }`, granted `roles/pubsub.publisher` on the topic |
| Subscribe | nobody | `subscribers = { <name> = "<member>" }` inside a subscription, granted `roles/pubsub.subscriber` on it |
| Deletion | `deletion_policy = "PREVENT"` on topics and subscriptions | `deletion_protection = { enabled = false }` for scratch environments |

`allUsers` and `allAuthenticatedUsers` are rejected everywhere. Every binding is additive: one IAM
member per grant.

Export subscriptions (BigQuery, Cloud Storage, Bigtable) and schemas are out of scope until a
consumer needs them (MS-1.5).

## Push subscriptions

A push subscription POSTs each message to `endpoint` with an OIDC token for
`service_account_email`; the endpoint verifies it. The token's audience is `audience` when set,
otherwise the endpoint URL. Pub/Sub's service agent mints that token. In a project created
before 2021-04-08 (strictly, one whose Pub/Sub service agent was enabled on or before that date),
the agent lacks the right by default: grant
`service-<project-number>@gcp-sa-pubsub.iam.gserviceaccount.com`
`roles/iam.serviceAccountTokenCreator` on the push service account, through
`gcp/service-account`'s `impersonation`. Newer projects have the grant by default.

## Dead lettering

A message that fails `max_delivery_attempts` times moves to `<topic>-dead-letter`. That topic
always has a subscription, `<topic>-dead-letter`, because Pub/Sub drops what is published to a
topic nobody subscribes to. Read or replay from it, and alert on its backlog.

Pub/Sub moves the message as its project-level service agent,
`service-<project-number>@gcp-sa-pubsub.iam.gserviceaccount.com`. The module looks up the project
number and grants that agent publish on the dead-letter topic and subscribe on each source
subscription. The calling identity needs `resourcemanager.projects.get` for the lookup.

## Naming

The topic is `<prefix>-<name>`, where the prefix is `context.name_prefix` or
`<tenant>-<environment>-<component>`. Subscriptions add `-<key>` (keys up to 31 characters) and
the dead-letter resources add `-dead-letter`. Pub/Sub allows 3-255 characters of letters, digits
and `. _ ~ + % -`, starting with a letter and not with `goog`, so the topic name is capped at 223
characters. A precondition fails the plan otherwise.

## Cost shape

Billed per byte published and delivered, plus storage for retained messages: unacknowledged backlog
beyond the free window, acknowledged messages when `retain_acked_messages` is on, and the
dead-letter backlog. Retention is bounded at 31 days. An idle topic with no messages costs nothing.
`message_storage_policy` adds no charge of its own, but publishes from outside the allowed regions
are routed into them and bill as inter-region traffic.

## Adopting an existing topic

Set `name_override` to the existing topic name, add `moved` or `import` blocks for the topic and
each subscription, and require a plan that shows no changes (ADR-0013). Existing subscriptions keep
their names only if they already follow `<topic>-<key>`; otherwise import them under new keys and
expect a replacement.

```hcl
moved {
  from = google_pubsub_topic.tasks
  to   = module.tasks.google_pubsub_topic.this[0]
}
```

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | Nobody can publish or subscribe until named; no public principals; push always signs requests with an OIDC token; the service agent gets only the two grants dead lettering needs; `message_storage_policy` pins residency when a deployment needs it | A role beyond publisher and subscriber needs a direct IAM grant in the root; `enforce_in_transit` refuses publishers in other regions |
| Reliability | Subscriptions never expire; failed messages go to a kept dead-letter queue instead of looping or vanishing; deletion protection on every topic and subscription | A poison message waits in the dead-letter queue until someone replays or drops it |
| Cost optimization | 7-day backlog, acknowledged messages not kept, every retention capped at 31 days (MS-14.3) | Longer replay windows cost storage |
| Operational excellence | Names and labels derived from context; subscription names output for scalers | None |
| Performance | Redelivery backs off instead of hammering a failing subscriber | Backoff delays retries of transient failures by up to 10 minutes |
| Sustainability | Bounded retention removes messages nobody will read | None |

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
| [google_pubsub_subscription.dead_letter](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/pubsub_subscription) | resource |
| [google_pubsub_subscription.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/pubsub_subscription) | resource |
| [google_pubsub_subscription_iam_member.dead_letter_service_agent](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/pubsub_subscription_iam_member) | resource |
| [google_pubsub_subscription_iam_member.subscribers](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/pubsub_subscription_iam_member) | resource |
| [google_pubsub_topic.dead_letter](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/pubsub_topic) | resource |
| [google_pubsub_topic.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/pubsub_topic) | resource |
| [google_pubsub_topic_iam_member.dead_letter_service_agent](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/pubsub_topic_iam_member) | resource |
| [google_pubsub_topic_iam_member.publishers](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/pubsub_topic_iam_member) | resource |
| [google_project.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/data-sources/project) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| name | Logical name of this topic, unique within the component. Kebab-case. The topic name is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>. Subscriptions are named <topic>-<key>; the dead-letter topic and its subscription are <topic>-dead-letter. | `string` | n/a | yes |
| project_id | Project that owns the topic, its subscriptions and its dead-letter topic. | `string` | n/a | yes |
| dead_letter | Dead lettering for every subscription. When enabled and at least one subscription exists, the module creates <topic>-dead-letter (or name_override, when adopting an existing one: ADR-0013), a pull subscription of the same name that keeps undeliverable messages for retention_days (1-31), and the grants the Pub/Sub service agent needs to move messages there. topic_retention_days also keeps them on the dead-letter topic; null keeps them on the subscription only. | ```object({ enabled = optional(bool, true) retention_days = optional(number, 7) topic_retention_days = optional(number) name_override = optional(string) })``` | `{}` | no |
| deletion_protection | When enabled, Terraform refuses to destroy the topic, its subscriptions and the dead-letter topic (deletion_policy PREVENT). Destroying a subscription drops its backlog. | ```object({ enabled = optional(bool, true) })``` | `{}` | no |
| enabled | Set false to create nothing. Every output is then null or empty. | `bool` | `true` | no |
| encryption | Customer-managed encryption for the topic and the dead-letter topic. Null kms_key_name uses Google-managed keys. The Pub/Sub service agent needs encrypt and decrypt on the key. | ```object({ kms_key_name = optional(string) })``` | `{}` | no |
| message_retention_days | Keep messages on the topic itself for this many days (1-31), so a subscription can seek back or a new one replay them. Null: the topic keeps nothing; subscriptions hold their own backlog. | `number` | `null` | no |
| message_storage_policy | Data residency: the regions where messages published to the topic and the dead-letter topic may be stored, e.g. ["us-east1", "us-central1"]. Publishes from other regions are routed to an allowed one. enforce_in_transit = true also fails publish and subscribe calls made in regions outside the list. Null: no restriction beyond any organisation policy. | ```object({ allowed_persistence_regions = list(string) enforce_in_transit = optional(bool, false) })``` | `null` | no |
| name_override | Verbatim topic name, only for adopting a topic that predates the naming convention (ADR-0013). Leave null for new topics. | `string` | `null` | no |
| publishers | Principals granted roles/pubsub.publisher on the topic, keyed by a stable member name, so a principal created in the same apply can be granted. Each is an additive binding. Nobody can publish by default. Public principals are rejected. | `map(string)` | `{}` | no |
| subscriptions | Pull subscriptions on the topic, keyed by a short kebab-case name. Each retains unacknowledged messages for message_retention_days (1-31), never expires while idle unless expire_after_idle_days is set, retries with backoff between minimum_backoff_seconds and maximum_backoff_seconds, and sends a message to the dead-letter topic after max_delivery_attempts (5-100) when dead lettering is on. subscribers are principals granted roles/pubsub.subscriber on that subscription, keyed by a stable member name. push makes it a push subscription: Pub/Sub POSTs each message to endpoint (https) with an OIDC token for service_account_email, and audience if set (default: the endpoint URL). Unauthenticated push is not offered. | ```map(object({ ack_deadline_seconds = optional(number, 60) message_retention_days = optional(number, 7) retain_acked_messages = optional(bool, false) expire_after_idle_days = optional(number) max_delivery_attempts = optional(number, 5) minimum_backoff_seconds = optional(number, 10) maximum_backoff_seconds = optional(number, 600) enable_message_ordering = optional(bool, false) enable_exactly_once_delivery = optional(bool, false) filter = optional(string) subscribers = optional(map(string), {}) push = optional(object({ endpoint = string service_account_email = string audience = optional(string) })) }))``` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| dead_letter_subscription_id | Id of the subscription that keeps dead-lettered messages, for inspection and replay. Null when dead lettering is off. |
| dead_letter_topic_id | Dead-letter topic id. Null when dead lettering is off, no subscription exists, or the module is disabled. |
| subscription_ids | Subscription ids, projects/<project>/subscriptions/<name>, keyed like var.subscriptions. Empty when the module is disabled. |
| subscription_names | Short subscription names, keyed like var.subscriptions, for scalers and consumers that take a name. Empty when the module is disabled. |
| topic_id | Topic id, projects/<project>/topics/<name>, for publishers. Null when the module is disabled. |
| topic_name | Short topic name. Null when the module is disabled. |
<!-- END_TF_DOCS -->
