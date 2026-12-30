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
  description = "Logical name of the service, unique within the component. Kebab-case. The dashboard, monitors and SLO are titled <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null or empty."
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

variable "service_kind" {
  description = "What the service is: api, tool-server, agent, gateway or frontend. Sets the order of the dashboard; it hides nothing."
  type        = string
  default     = "api"
  nullable    = false

  validation {
    condition     = contains(["api", "tool-server", "agent", "gateway", "frontend"], var.service_kind)
    error_message = "service_kind must be api, tool-server, agent, gateway or frontend."
  }
}

variable "runbook_url" {
  description = "HTTPS link to the service's runbook. Every alert carries it."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^https://[^\\s]+$", var.runbook_url))
    error_message = "runbook_url must be an https:// URL."
  }
}

variable "requests" {
  description = <<-EOT
    What counts as a request, and so what errors, latency and the SLO are measured on:
      source         cloud-run or load-balancer (Google's metrics, through Datadog's Google Cloud
                     integration), or apm (trace metrics)
      resource       the Cloud Run service name, the URL map name, or the APM service name
      project_id     project the service runs in; needed when several are integrated
      env            apm only, and required there: the value of the env tag
      metric         apm only: the entry span's trace metric, without a suffix. The default is what
                     OpenTelemetry HTTP servers get under Datadog's current operation names
      failed_filter  apm only: the tag filter that selects failed requests
      endpoint_tag   tag naming the route, for the per-endpoint panels
      version_tag    tag naming the release, for the release panels
    A traced service should use apm: Google's metrics arrive about eight minutes late and cannot tell
    one route from another.
  EOT
  type = object({
    source        = string
    resource      = string
    project_id    = optional(string)
    env           = optional(string)
    metric        = optional(string, "trace.http.server.request")
    failed_filter = optional(string, "http.status_code:5*")
    endpoint_tag  = optional(string)
    version_tag   = optional(string)
  })
  nullable = false

  validation {
    condition     = contains(["cloud-run", "load-balancer", "apm"], var.requests.source)
    error_message = "requests.source must be cloud-run, load-balancer or apm."
  }

  validation {
    condition     = can(regex("^[A-Za-z0-9][A-Za-z0-9._/-]*$", var.requests.resource)) && (var.requests.source == "apm" || !strcontains(var.requests.resource, "/"))
    error_message = "requests.resource must be a plain name of letters, digits, dots, hyphens and underscores (and slashes for apm). For Google's resources, use the short name, not the path that a resource's id returns: a query on a path finds nothing, which looks healthy."
  }

  validation {
    condition     = var.requests.source != "apm" || var.requests.env != null
    error_message = "requests.env is required for apm: without it the alerts mix every environment's traffic."
  }

  # The SLO counts successes by negating this filter, and ! applies to one tag.
  validation {
    condition     = can(regex("^[^\\s,!{}()]+:[^\\s,!{}()]+$", var.requests.failed_filter))
    error_message = "requests.failed_filter must be a single tag filter, such as http.status_code:5*."
  }

  validation {
    condition     = can(regex("^trace\\.[A-Za-z0-9_.]+$", var.requests.metric)) && !can(regex("\\.(hits|errors|duration|apdex)$", var.requests.metric))
    error_message = "requests.metric must be a trace metric without its suffix, such as trace.http.server.request."
  }
}

variable "thresholds" {
  description = <<-EOT
    When the request alerts fire:
      error_pct            failed share of requests over 5 minutes
      error_min_failures   failures it takes in those 5 minutes, so one failure at night stays quiet
      latency_p95_ms       95th percentile over one hour; null for no latency alert
      latency_min_requests requests it takes in that hour, so one slow request at night stays quiet
      expect_traffic       alert when no request arrives for 30 minutes; only for a service with constant traffic
  EOT
  type = object({
    error_pct            = optional(number, 5)
    error_min_failures   = optional(number, 2)
    latency_p95_ms       = optional(number)
    latency_min_requests = optional(number, 20)
    expect_traffic       = optional(bool, false)
  })
  default  = {}
  nullable = false

  validation {
    condition     = var.thresholds.error_pct > 0 && var.thresholds.error_pct < 100
    error_message = "thresholds.error_pct must be between 0 and 100."
  }

  validation {
    condition     = alltrue([for n in [var.thresholds.error_min_failures, var.thresholds.latency_min_requests] : try(n >= 1 && floor(n) == n, false)])
    error_message = "thresholds.error_min_failures and latency_min_requests must be whole numbers of at least 1."
  }

  validation {
    condition     = var.thresholds.latency_p95_ms == null || try(var.thresholds.latency_p95_ms > 0, false)
    error_message = "thresholds.latency_p95_ms must be above 0."
  }
}

variable "slo" {
  description = "Availability objective and its burn-rate alerts; null for none. target_pct is the share of requests that must succeed over 30 days, the one window that suits the burn rates and that Datadog has. low_traffic is required: true below a few hundred requests an hour, where the standard windows fire on one or two failures; its alerts then look back 3 and 7 days, and take 5 failures to page and 2 to post. min_failures raises that. policy_url links the error budget policy. Leave it null outside production."
  type = object({
    target_pct   = number
    low_traffic  = bool
    min_failures = optional(number, 1)
    policy_url   = optional(string)
  })
  default = null

  validation {
    condition     = var.slo == null || try(var.slo.target_pct >= 93.1 && var.slo.target_pct <= 99.999, false)
    error_message = "slo.target_pct must be between 93.1 and 99.999."
  }

  validation {
    condition     = try(var.slo.policy_url, null) == null || can(regex("^https://[^\\s]+$", var.slo.policy_url))
    error_message = "slo.policy_url must be an https:// URL."
  }
}

variable "routing" {
  description = "Who hears about an alert, by its priority (1 outage to 4 informational). page_up_to is the highest priority that pages, notify_up_to the highest that posts. reach caps both: page, post (never page) or none. Set reach = \"post\" in a non-production root. The handles are left out of a message that should not reach them."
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
  description = "How far behind now the monitors on Google's metrics read. Datadog collects them seven to eight minutes late and recommends 15 minutes for any cloud provider. Trace metrics use one minute."
  type        = number
  default     = 900
  nullable    = false

  validation {
    condition     = var.evaluation_delay_seconds >= 0 && var.evaluation_delay_seconds <= 3600
    error_message = "evaluation_delay_seconds must be from 0 to 3600."
  }
}

variable "cloud_run" {
  description = "Cloud Run service behind this one, for the platform and log panels and the memory alert; null for none. expect_instances = true alerts when no instance runs for 10 minutes: set it only with a minimum of one instance."
  type = object({
    service          = string
    project_id       = optional(string)
    expect_instances = optional(bool, false)
    memory_pct       = optional(number, 90)
  })
  default = null

  validation {
    condition     = var.cloud_run == null || try(var.cloud_run.memory_pct > 0 && var.cloud_run.memory_pct <= 100, false)
    error_message = "cloud_run.memory_pct must be above 0 and at most 100."
  }

  validation {
    condition     = var.cloud_run == null || can(regex("^[A-Za-z0-9][A-Za-z0-9._-]*$", var.cloud_run.service))
    error_message = "cloud_run.service must be the short name, not the path that a resource's id returns: a query on a path finds nothing, which looks healthy."
  }
}

variable "load_balancer" {
  description = "Load balancer in front of the service, for the panels that tell its own failures from the service's; null for none."
  type = object({
    url_map    = string
    project_id = optional(string)
  })
  default = null

  validation {
    condition     = var.load_balancer == null || can(regex("^[A-Za-z0-9][A-Za-z0-9._-]*$", var.load_balancer.url_map))
    error_message = "load_balancer.url_map must be the short name, not the path that a resource's id returns: a query on a path finds nothing, which looks healthy."
  }
}

variable "uptime_checks" {
  description = "Public HTTPS addresses Datadog calls from several locations, keyed by a stable name. Each gets a priority 1 alert when two locations fail. This is the only alert that sees a service no request reaches. content, when set, must appear in the response. Each run is billed, once per location."
  type = map(object({
    url            = string
    content        = optional(string)
    period_seconds = optional(number, 300)
    locations      = optional(list(string), ["aws:us-east-1", "aws:us-west-2", "aws:eu-west-1"])
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for u in values(var.uptime_checks) : can(regex("^https://[^\\s]+$", u.url))])
    error_message = "uptime_checks url must be an https:// URL."
  }

  validation {
    condition     = alltrue([for u in values(var.uptime_checks) : try(u.period_seconds >= 60 && u.period_seconds <= 3600 && length(distinct(u.locations)) >= 2, false)])
    error_message = "uptime_checks need a period_seconds from 60 to 3600 and at least two locations: one failing location is usually the network in between."
  }
}

variable "databases" {
  description = "Cloud SQL instances the service depends on, keyed by a stable name. id is <project>:<instance>. Each gets a priority 1 alert when down and a priority 2 alert when its disk passes disk_pct. Set alerts = false when another service already alerts on it."
  type = map(object({
    id       = string
    disk_pct = optional(number, 90)
    alerts   = optional(bool, true)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for d in values(var.databases) : can(regex("^([a-z0-9.-]+:)?[a-z0-9-]+:[a-z][a-z0-9-]*$", d.id))])
    error_message = "databases id must be <project>:<instance>."
  }

  validation {
    condition     = alltrue([for d in values(var.databases) : try(d.disk_pct > 0 && d.disk_pct < 100, false)])
    error_message = "databases disk_pct must be between 0 and 100."
  }
}

variable "subscriptions" {
  description = "Pub/Sub subscriptions the service consumes, keyed by a stable name. Each gets a priority 2 alert when its oldest message waits longer than max_age_seconds, and another when a message is given up on and sent to the dead-letter topic."
  type = map(object({
    id              = string
    project_id      = optional(string)
    max_age_seconds = optional(number, 900)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for s in values(var.subscriptions) : try(s.max_age_seconds >= 60, false)])
    error_message = "subscriptions max_age_seconds must be at least 60."
  }

  validation {
    condition     = alltrue([for s in values(var.subscriptions) : can(regex("^[A-Za-z0-9][A-Za-z0-9._-]*$", s.id))])
    error_message = "subscriptions id must be the short name, not the path that a resource's id returns: a query on a path finds nothing, which looks healthy."
  }
}

variable "jobs" {
  description = "Cloud Run jobs that belong to the service, keyed by a stable name. A failed execution gets a priority 2 alert. every_minutes, when set, also alerts when no execution succeeds for twice that long: a job that never starts never fails."
  type = map(object({
    job           = string
    project_id    = optional(string)
    every_minutes = optional(number)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for j in values(var.jobs) : j.every_minutes == null || try(j.every_minutes >= 5 && j.every_minutes <= 5040, false)])
    error_message = "jobs every_minutes must be from 5 to 5040: twice the interval has to fit in one week, the longest window a monitor reads."
  }

  validation {
    condition     = alltrue([for j in values(var.jobs) : can(regex("^[A-Za-z0-9][A-Za-z0-9._-]*$", j.job))])
    error_message = "jobs job must be the short name, not the path that a resource's id returns: a query on a path finds nothing, which looks healthy."
  }
}

variable "log_events" {
  description = "Named log events to chart, keyed by the title shown. The value is a Datadog count metric, such as an entry of datadog/platform's log_metric_names, or a Google log-based metric (gcp.logging.user.<name>)."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for m in values(var.log_events) : can(regex("^[a-zA-Z][a-zA-Z0-9_.]*$", m))])
    error_message = "log_events values must be Datadog metric names."
  }
}

variable "logs_query" {
  description = "Datadog log search that selects this service's logs, such as service:orders-api, for the panel of latest errors; null for none."
  type        = string
  default     = null
}

variable "dependencies" {
  description = "Outgoing calls: the trace metric of client spans, without a suffix, the tag naming the callee and the tag filter that selects this service; null for none. Datadog keeps few span attributes as tags on trace metrics; resource_name is always there."
  type = object({
    metric = optional(string, "trace.http.client.request")
    tag    = optional(string, "resource_name")
    filter = string
  })
  default = null
}

variable "tool_calls" {
  description = "Tool calls of an agent or tool server: a count metric, the tag naming the tool and the tag filter that selects failed calls; null for none."
  type = object({
    metric       = string
    tool_tag     = string
    error_filter = optional(string, "outcome:error")
  })
  default = null
}

variable "browser_errors_query" {
  description = "Datadog metric query for errors seen in browsers, for a frontend; null for none."
  type        = string
  default     = null
}

variable "release" {
  description = "Version now deployed, shown beside the release panels; null for none."
  type        = string
  default     = null
}

variable "failure_scenarios" {
  description = "How this service fails, in the order a responder should check: what happens, which panel shows it, and what alerts."
  type = list(object({
    scenario = string
    shown_by = string
    alerts   = string
  }))
  default  = []
  nullable = false
}

variable "alerts" {
  description = <<-EOT
    Further alerts, keyed by a stable name:
      title, summary   what is wrong, and what it means for the people using the service
      action           what to do first
      query            Datadog monitor query up to the comparison, window included, such as
                       sum(last_1h):sum:orders.refunds{!outcome:ok} by {outcome}.as_count()
      op               gt (default) or lt
      priority         1 outage, 2 needs work today, 3 worth a look, 4 informational; default 3
      no_data          ok (default), or alert for a heartbeat, whose silence is the fault
      delay_seconds    how far behind now it reads; use 900 for Google's metrics; default 60
    Alert on everything but the good outcomes (!outcome:ok), so a new failure alerts without an edit.
    Never set a threshold the service crosses on a normal day.
  EOT
  type = map(object({
    title         = string
    summary       = string
    action        = string
    query         = string
    threshold     = number
    op            = optional(string, "gt")
    priority      = optional(number, 3)
    no_data       = optional(string, "ok")
    delay_seconds = optional(number, 60)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for a in values(var.alerts) : alltrue([for s in [a.title, a.summary, a.action] : length(trimspace(s)) > 0])])
    error_message = "alerts need a title, a summary and an action."
  }

  validation {
    condition     = alltrue([for a in values(var.alerts) : can(regex("^(avg|sum|min|max|change|pct_change|percentile)\\([^<>=]+\\):[^<>=]+$", a.query))])
    error_message = "alerts query must start with its time window, such as sum(last_1h):, and end before the comparison: that goes in op and threshold."
  }

  validation {
    condition     = alltrue([for a in values(var.alerts) : try(contains(["gt", "lt"], a.op) && contains(["ok", "alert"], a.no_data) && contains([1, 2, 3, 4], a.priority) && a.delay_seconds >= 0, false)])
    error_message = "alerts op must be gt or lt, no_data ok or alert, priority 1 to 4 and delay_seconds 0 or more."
  }

  # A missing series never satisfies lt, so a heartbeat that ignores silence can never fire.
  validation {
    condition     = alltrue([for a in values(var.alerts) : try(a.op != "lt" || a.no_data == "alert", false)])
    error_message = "alerts with op = \"lt\" need no_data = \"alert\": when the thing stops completely there is no value left to compare."
  }
}

variable "panels" {
  description = "Further dashboard groups, placed after the built-in ones. Each query has a Datadog metric query in expr and a legend; grouped series add their own tags to it. type is timeseries (default), bars, stat, or top for a ranked list. aggregator reduces a stat or top query to one number: sum (default), avg, max, min, last or percentile."
  type = list(object({
    title = string
    panels = list(object({
      title       = string
      description = optional(string, "")
      type        = optional(string, "timeseries")
      queries = list(object({
        expr       = string
        legend     = optional(string, "")
        aggregator = optional(string, "sum")
      }))
    }))
  }))
  default  = []
  nullable = false

  validation {
    condition     = alltrue(flatten([for g in var.panels : [for p in g.panels : contains(["timeseries", "bars", "stat", "top"], p.type) && length(p.queries) > 0 && length(p.queries) <= 6]]))
    error_message = "panels type must be timeseries, bars, stat or top, with one to six queries."
  }

  validation {
    condition     = alltrue(flatten([for g in var.panels : [for p in g.panels : [for q in p.queries : contains(["sum", "avg", "max", "min", "last", "percentile"], q.aggregator)]]]))
    error_message = "panels aggregator must be sum, avg, max, min, last or percentile."
  }
}

variable "catalog" {
  description = "Entry in Datadog's software catalog; null for none. The catalog is one list for the whole organization, so set this in one environment's root only, normally production. owner is a Datadog team handle. tier says how much depends on the service, lifecycle where it stands."
  type = object({
    owner       = string
    description = string
    tier        = optional(string)
    lifecycle   = optional(string, "production")
    repo_url    = optional(string)
    docs_url    = optional(string)
    depends_on  = optional(list(string), [])
  })
  default = null

  validation {
    condition     = var.catalog == null || alltrue([for u in [try(var.catalog.repo_url, null), try(var.catalog.docs_url, null)] : u == null || can(regex("^https://[^\\s]+$", u))])
    error_message = "catalog repo_url and docs_url must be https:// URLs."
  }
}
