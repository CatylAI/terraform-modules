variable "context" {
  description = "Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3)."
  type = object({
    tenant               = string
    environment          = string
    component            = string
    repo                 = string
    labels               = optional(map(string), {})
    allowed_environments = optional(list(string))
    name_prefix          = optional(string)
  })
  nullable = false
}

variable "name" {
  description = "Logical name of the service, unique within the component. Kebab-case. The dashboard and monitors are titled <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null or empty. Once log_indexes exist, false is refused at plan by design: it would delete them and their logs (README)."
  type        = bool
  default     = true
  nullable    = false
}

variable "name_override" {
  description = "Verbatim title, only for adopting a dashboard and monitors that predate the naming convention (ADR-0013). Leave null for new ones."
  type        = string
  default     = null
}

variable "handles" {
  description = "Datadog notification handles: page for what must wake someone (an on-call or pager handle), notify for the team channel. The plan fails when an alert should page or post and has no handle."
  type = object({
    page   = optional(string)
    notify = optional(string)
  })
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for h in [var.handles.page, var.handles.notify] : h == null || can(regex("^@[^\\s@{}][^\\s{}]*$", h))])
    error_message = "handles must be one Datadog handle each, starting with @ and without spaces, such as @slack-orders."
  }
}

variable "runbook_url" {
  description = "HTTPS link to the runbook for the monitoring platform. Every alert carries it."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^https://[^\\s]+$", var.runbook_url))
    error_message = "runbook_url must be an https:// URL."
  }
}

variable "routing" {
  description = "Who hears about the platform's own alerts, as in datadog/service: page_up_to is the highest priority that pages, notify_up_to the highest that posts, and reach caps both (page, post or none)."
  type = object({
    reach        = optional(string, "page")
    page_up_to   = optional(number, 1)
    notify_up_to = optional(number, 2)
  })
  default  = {}
  nullable = false

  validation {
    condition     = contains(["page", "post", "none"], var.routing.reach)
    error_message = "routing.reach must be page, post or none."
  }

  validation {
    condition     = contains([1, 2], var.routing.page_up_to) && contains([1, 2, 3, 4], var.routing.notify_up_to) && var.routing.notify_up_to >= var.routing.page_up_to
    error_message = "routing.page_up_to must be 1 or 2, and routing.notify_up_to 1 to 4 and at least page_up_to."
  }
}

variable "evaluation_delay_seconds" {
  description = "How far behind now the monitors on Google's metrics read. Datadog collects them seven to eight minutes late and recommends 15 minutes for any cloud provider. Everything else uses one minute."
  type        = number
  default     = 900
  nullable    = false

  validation {
    condition     = var.evaluation_delay_seconds >= 0 && var.evaluation_delay_seconds <= 3600
    error_message = "evaluation_delay_seconds must be from 0 to 3600."
  }
}

variable "google_integration" {
  description = <<-EOT
    Datadog's Google Cloud integration, without a key; null for none:
      service_account_email  the account Datadog acts as. Create it in the root, with
                             roles/monitoring.viewer and roles/cloudasset.viewer on each project, then
                             let the output google_principal impersonate it
      projects               ids of the projects to read. Every project costs reads and metrics
      regions                locations to read; empty for all
      disabled_namespaces    metric namespaces to leave out, such as compute; each one costs reads
      collect_resources      also collect the resources themselves, not only metrics
    One root owns it for each service account.
  EOT
  type = object({
    service_account_email = string
    projects              = list(string)
    regions               = optional(list(string), [])
    disabled_namespaces   = optional(list(string), [])
    collect_resources     = optional(bool, false)
  })
  default = null

  validation {
    condition     = var.google_integration == null || can(regex("^[a-z][a-z0-9-]+@[a-z][a-z0-9-]+\\.iam\\.gserviceaccount\\.com$", var.google_integration.service_account_email))
    error_message = "google_integration.service_account_email must be a service account's address."
  }

  validation {
    condition     = var.google_integration == null || try(length(var.google_integration.projects) > 0 && alltrue([for p in var.google_integration.projects : can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", p))]), false)
    error_message = "google_integration.projects must name at least one GCP project id: without a list Datadog reads every project the account can see."
  }
}

variable "canary_query" {
  description = "Datadog metric query that always returns something while Google's metrics arrive. When it stops, every other alert on them is blind, so this one fires at priority 1. Null uses the count of log entries if google_integration is set, and no canary otherwise. Set it when another root owns the integration."
  type        = string
  default     = null

  validation {
    condition     = var.canary_query == null || can(regex("^[a-z0-9]+:[^<>=]+$", var.canary_query))
    error_message = "canary_query must be a metric query without a window or a comparison, such as sum:gcp.logging.log_entry_count{*}.as_count()."
  }
}

variable "log_indexes" {
  description = <<-EOT
    Log indexes, in order. A log goes into the first index whose filter matches and no other, so the
    list splits all logs without overlap. The last filter must be *, or logs that match nothing are lost:
      name            index name; it cannot be changed, or used again once deleted
      filter          log search that selects its logs
      retention_days  days kept for search; your contract sets which numbers are allowed; default 15
      flex_days       total days kept, with the rest in the cheaper Flex tier; null for none
      daily_limit     most events a day. Datadog drops the rest from the index until the next day
      warning_pct     share of daily_limit that raises an alert; default 80
      exclusions      logs not to index, in order: name, filter, and the share to leave out (0 to 1).
                      They still count in log_metrics and still cost ingestion
    This is the whole organization's list, so one root owns it, and every index must be in it.
  EOT
  type = list(object({
    name           = string
    filter         = string
    retention_days = optional(number, 15)
    flex_days      = optional(number)
    daily_limit    = number
    warning_pct    = optional(number, 80)
    exclusions = optional(list(object({
      name   = string
      filter = string
      share  = optional(number, 1)
    })), [])
  }))
  default  = []
  nullable = false

  validation {
    condition     = alltrue([for i in var.log_indexes : can(regex("^[a-z][a-z0-9-]*$", i.name))]) && length(distinct([for i in var.log_indexes : i.name])) == length(var.log_indexes)
    error_message = "log_indexes names must be unique, in lowercase letters, digits and hyphens."
  }

  validation {
    condition     = length(var.log_indexes) == 0 || try(index([for i in var.log_indexes : trimspace(i.filter)], "*") == length(var.log_indexes) - 1, false)
    error_message = "The last log index, and only the last, must have the filter *: without it unmatched logs are lost, and an earlier one starves the rest."
  }

  validation {
    condition     = alltrue([for i in var.log_indexes : try(i.retention_days >= 1 && i.retention_days <= 360 && (i.flex_days == null ? true : i.flex_days >= i.retention_days), false)])
    error_message = "log_indexes retention_days must be from 1 to 360, and flex_days, which includes it, no less."
  }

  validation {
    condition     = alltrue([for i in var.log_indexes : try(i.daily_limit >= 1 && i.warning_pct >= 50 && i.warning_pct < 100, false)])
    error_message = "log_indexes need a daily_limit of at least 1 and a warning_pct from 50 to 99."
  }

  validation {
    condition     = alltrue(flatten([for i in var.log_indexes : [for e in i.exclusions : try(e.share > 0 && e.share <= 1, false)]]))
    error_message = "log_indexes exclusions share must be above 0 and at most 1."
  }
}

variable "log_pipelines" {
  description = <<-EOT
    Log pipelines, keyed by the name shown. Each reads the logs that match filter and copies attributes
    to where Datadog looks for them. Every value is a list of attribute paths, tried in order:
      status_from, service_from, message_from, date_from, trace_id_from, span_id_from
      tags_from   tag name => attribute paths, for tags that log_metrics or searches need
    Google's logs carry severity, for example, and a trace id links a log to its trace. Pipelines
    belong to the whole organization, so one root owns each.
  EOT
  type = map(object({
    filter        = string
    status_from   = optional(list(string), [])
    service_from  = optional(list(string), [])
    message_from  = optional(list(string), [])
    date_from     = optional(list(string), [])
    trace_id_from = optional(list(string), [])
    span_id_from  = optional(list(string), [])
    tags_from     = optional(map(list(string)), {})
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for p in values(var.log_pipelines) : length(concat(p.status_from, p.service_from, p.message_from, p.date_from, p.trace_id_from, p.span_id_from, keys(p.tags_from))) > 0])
    error_message = "log_pipelines need at least one *_from: a pipeline without one does nothing."
  }
}

variable "log_metrics" {
  description = <<-EOT
    Metrics made from logs, keyed by a stable name. They count every log that arrives, also those no
    index keeps:
      filter    log search that selects the logs
      group_by  tag name => attribute or tag to split by; default env and service. Every combination of
                values is billed as a custom metric, so never split by something without a limit
      measure   attribute holding a number, for a distribution; null counts logs
      name      metric name; default logs.<key>
    One root owns each. Chart them through datadog/service's log_events.
  EOT
  type = map(object({
    filter   = string
    group_by = optional(map(string), { env = "env", service = "service" })
    measure  = optional(string)
    name     = optional(string)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for k, m in var.log_metrics : can(regex("^[a-z][a-z0-9_.]*$", m.name == null ? k : m.name))])
    error_message = "log_metrics names must be lowercase letters, digits, underscores and dots."
  }

  validation {
    condition     = alltrue([for m in values(var.log_metrics) : try(length(m.group_by) <= 5, false)])
    error_message = "log_metrics group_by takes at most five tags: the number of metrics is the product of their values."
  }

  validation {
    condition     = alltrue(flatten([for m in values(var.log_metrics) : [for t, path in m.group_by : !can(regex("(?i)((user|customer|account|request|trace|span|session|message|order|transaction|event|insert)[._-]?id|uuid|guid|e?mail|(^|[._@-])(ip|url|timestamp))$", path))]]))
    error_message = "log_metrics group_by must not use ids, addresses or times: each value would become a metric of its own. Search the logs for those."
  }
}

variable "sensitive_data" {
  description = <<-EOT
    Scanner that finds sensitive data as it arrives and replaces it before it is stored; null for none.
    It is billed by the volume it reads:
      filter    which data to scan; default everything
      products  logs (default), apm, rum or events
      rules     keyed by a stable name, each with pattern (a regular expression) or
                standard_pattern_id (one of Datadog's own, from the data source
                datadog_sensitive_data_scanner_standard_pattern); keywords that must come shortly
                before a match; exclude, attribute paths to leave alone; and action, redact (default),
                hash, or none, which only tags the match
    With redact or hash the original value is not kept; with none it stays in the log. One root owns the
    scanner. It is a safety net: the data has left your network by then, so stop it in the application first.
  EOT
  type = object({
    filter   = optional(string, "*")
    products = optional(list(string), ["logs"])
    rules = map(object({
      pattern             = optional(string)
      standard_pattern_id = optional(string)
      keywords            = optional(list(string), [])
      exclude             = optional(list(string), [])
      action              = optional(string, "redact")
      priority            = optional(number, 1)
    }))
  })
  default = null

  validation {
    condition     = var.sensitive_data == null || try(length(var.sensitive_data.products) > 0 && length(setsubtract(var.sensitive_data.products, ["logs", "apm", "rum", "events"])) == 0, false)
    error_message = "sensitive_data.products must be one or more of logs, apm, rum and events."
  }

  validation {
    condition     = var.sensitive_data == null || try(length(var.sensitive_data.rules) > 0 && alltrue([for r in values(var.sensitive_data.rules) : (r.pattern == null) != (r.standard_pattern_id == null)]), false)
    error_message = "sensitive_data needs at least one rule, each with either pattern or standard_pattern_id."
  }

  validation {
    condition     = var.sensitive_data == null || try(alltrue([for r in values(var.sensitive_data.rules) : contains(["redact", "hash", "none"], r.action) && contains([1, 2, 3, 4, 5], r.priority) && length(r.keywords) <= 30]), false)
    error_message = "sensitive_data rules need an action of redact, hash or none, a priority from 1 to 5 and at most 30 keywords."
  }
}

variable "log_sinks" {
  description = "Log sinks whose export must not fail, keyed by a stable name. The value is the sink's name. Each gets a priority 2 alert when an entry cannot be delivered."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for s in values(var.log_sinks) : can(regex("^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$", s))])
    error_message = "log_sinks values must be sink names, without the project path."
  }
}

variable "nat_gateways" {
  description = "Cloud NAT gateways, keyed by a stable name. The value is the gateway's name. Each gets a priority 2 alert when it drops traffic for want of ports: new outgoing connections then fail at random."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for g in values(var.nat_gateways) : can(regex("^[a-z]([-a-z0-9]*[a-z0-9])?$", g))])
    error_message = "nat_gateways values must be gateway names."
  }
}

variable "collector" {
  description = <<-EOT
    OpenTelemetry Collector that forwards the services' telemetry; null for none:
      filter      tag filter that finds its own metrics, such as service:otel-collector
      signals     what it carries: spans, metric_points and log_records; default all three
      failed_pct  share of data it may fail to send before the priority 2 alert
      queue_pct   how full its sending queue may get before the priority 2 alert
    It also gets a priority 1 alert when its metrics stop. Turn on its internal metrics first.
  EOT
  type = object({
    filter     = string
    signals    = optional(set(string), ["spans", "metric_points", "log_records"])
    failed_pct = optional(number, 5)
    queue_pct  = optional(number, 80)
  })
  default = null

  validation {
    condition     = var.collector == null || can(regex("^[^\\s{}:]+:[^\\s{}]+$", var.collector.filter))
    error_message = "collector.filter must hold at least one tag, such as service:otel-collector."
  }

  validation {
    condition     = var.collector == null || try(length(var.collector.signals) > 0 && length(setsubtract(var.collector.signals, ["spans", "metric_points", "log_records"])) == 0, false)
    error_message = "collector.signals must be one or more of spans, metric_points and log_records."
  }

  validation {
    condition     = var.collector == null || try(var.collector.failed_pct > 0 && var.collector.failed_pct < 100 && var.collector.queue_pct > 0 && var.collector.queue_pct < 100, false)
    error_message = "collector.failed_pct and queue_pct must be between 0 and 100."
  }
}
