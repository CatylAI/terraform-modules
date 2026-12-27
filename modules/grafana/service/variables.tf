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
  description = "Logical name of the service, unique within the component. Kebab-case. The dashboard and rule groups are titled <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null or empty."
  type        = bool
  default     = true
  nullable    = false
}

variable "publish" {
  description = "Create the dashboard and alerts in Grafana. Set false for a Grafana that reads its dashboards from files and evaluates no alerts, such as one that runs only while someone looks at it: the module then creates nothing and dashboard_json holds the dashboard, without its list of alerts."
  type        = bool
  default     = true
  nullable    = false
}

variable "name_override" {
  description = "Verbatim title, only for adopting a dashboard and rules that predate the naming convention (ADR-0013). Leave null for new ones."
  type        = string
  default     = null
}

variable "datasource" {
  description = "Where the metrics are read from. type is stackdriver (Google Cloud Monitoring, the default) or prometheus. project_id is the project whose metrics scope covers the service, and is required for stackdriver. logs_uid is a Google Cloud Logging data source for the log panel; leave it null for none."
  type = object({
    uid        = string
    type       = optional(string, "stackdriver")
    project_id = optional(string)
    logs_uid   = optional(string)
  })
  nullable = false

  validation {
    condition     = contains(["stackdriver", "prometheus"], var.datasource.type)
    error_message = "datasource.type must be stackdriver or prometheus."
  }

  validation {
    condition     = var.datasource.type != "stackdriver" || var.datasource.project_id != null
    error_message = "datasource.project_id is required for stackdriver: Grafana sends no query without a project."
  }
}

variable "folder" {
  description = "Existing Grafana folder for the dashboard and rules, as { uid = \"...\" }. Leave null and the module creates one, titled like the dashboard."
  type        = object({ uid = string })
  default     = null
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
      source          cloud-run or load-balancer (metrics Google already collects), or otel (the
                      OpenTelemetry HTTP server metric, which the service must send)
      resource        the Cloud Run service name, the URL map name of a global external load balancer, or
                      the OpenTelemetry service.name
      project_id      project the service runs in; needed when the metrics scope covers several
      metric          otel only: the histogram's PromQL name, without _count or _bucket
      endpoint_label  label naming the route, for the per-endpoint panels
      version_label   label naming the release, for the release panels
    A service that sends OpenTelemetry metrics should use otel: a platform metric cannot tell one route
    from another.
  EOT
  type = object({
    source         = string
    resource       = string
    project_id     = optional(string)
    metric         = optional(string, "http_server_request_duration_seconds")
    endpoint_label = optional(string)
    version_label  = optional(string)
  })
  nullable = false

  validation {
    condition     = contains(["cloud-run", "load-balancer", "otel"], var.requests.source)
    error_message = "requests.source must be cloud-run, load-balancer or otel."
  }

  validation {
    condition     = can(regex("^[A-Za-z0-9][A-Za-z0-9._/-]*$", var.requests.resource)) && (var.requests.source == "otel" || !strcontains(var.requests.resource, "/"))
    error_message = "requests.resource must be a plain name of letters, digits, dots, hyphens and underscores (and slashes for otel). For Google's resources, use the short name, not the path that a resource's id returns: a query on a path finds nothing, which looks healthy."
  }

  validation {
    condition     = can(regex("^[a-zA-Z_:][a-zA-Z0-9_:]*$", var.requests.metric))
    error_message = "requests.metric must be a PromQL metric name without a selector."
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
  description = "Availability objective and its burn-rate alerts; null for none. target_pct is the share of requests that must succeed over window_days. low_traffic is required: true below a few hundred requests an hour, where the standard windows fire on one or two failures; its alerts then look back 3 and 7 days, and take 5 failures to page and 2 to post. min_failures raises that. policy_url links the error budget policy."
  type = object({
    target_pct   = number
    low_traffic  = bool
    window_days  = optional(number, 30)
    min_failures = optional(number, 1)
    policy_url   = optional(string)
  })
  default = null

  validation {
    condition     = var.slo == null || try(var.slo.target_pct >= 93.1 && var.slo.target_pct <= 99.999, false)
    error_message = "slo.target_pct must be between 93.1 and 99.999."
  }

  validation {
    condition     = var.slo == null || try(contains([28, 30], var.slo.window_days), false)
    error_message = "slo.window_days must be 28 or 30: the burn rates are made for about a month, and Google keeps Cloud Run metrics for six weeks."
  }

  validation {
    condition     = try(var.slo.policy_url, null) == null || can(regex("^https://[^\\s]+$", var.slo.policy_url))
    error_message = "slo.policy_url must be an https:// URL."
  }
}

variable "routing" {
  description = "Who hears about an alert, by its priority (1 outage to 4 informational). page_up_to is the highest priority that pages, notify_up_to the highest that posts. reach caps both: page, post (never page) or none. An alert whose query fails is posted whatever its priority. Set reach = \"post\" in a non-production root. The module only labels the alerts; grafana/platform delivers them."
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
  description = "How far behind now the alerts read. Google publishes its metrics up to about four minutes late, and an alert that reads the newest minutes sees a dip that is not there. Set 0 for metrics that arrive at once."
  type        = number
  default     = 240
  nullable    = false

  validation {
    condition     = var.evaluation_delay_seconds >= 0 && var.evaluation_delay_seconds <= 900
    error_message = "evaluation_delay_seconds must be from 0 to 900."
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
  description = "Global external load balancer in front of the service, for the panels that tell its own failures from the service's; null for none."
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
  description = "Cloud Monitoring uptime checks on this service, keyed by a stable name, e.g. from gcp/monitoring's uptime_check_ids. Each gets a priority 1 alert when two or more regions fail for 10 minutes, or for two rounds of a check that runs less often than every 5 minutes (period_seconds, default 300). This is the only alert that sees a service no request reaches."
  type = map(object({
    check_id       = string
    project_id     = optional(string)
    period_seconds = optional(number, 300)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for u in values(var.uptime_checks) : can(regex("^[A-Za-z0-9][A-Za-z0-9._-]*$", u.check_id))])
    error_message = "uptime_checks check_id must be the short name, not the path that a resource's id returns: a query on a path finds nothing, which looks healthy."
  }

  validation {
    condition     = alltrue([for u in values(var.uptime_checks) : try(contains([60, 300, 600, 900], u.period_seconds), false)])
    error_message = "uptime_checks period_seconds must be 60, 300, 600 or 900, as set on the check."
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
    condition     = alltrue([for j in values(var.jobs) : j.every_minutes == null || try(j.every_minutes >= 5 && j.every_minutes <= 10080, false)])
    error_message = "jobs every_minutes must be from 5 to 10080 (one week)."
  }

  validation {
    condition     = alltrue([for j in values(var.jobs) : can(regex("^[A-Za-z0-9][A-Za-z0-9._-]*$", j.job))])
    error_message = "jobs job must be the short name, not the path that a resource's id returns: a query on a path finds nothing, which looks healthy."
  }
}

variable "log_events" {
  description = "Named log events to chart, keyed by the title shown: metric is the PromQL name of a log-based metric, such as an entry of gcp/logging's metric_promql_names, and resource_type the kind of resource that writes the line. Google refuses the query without it."
  type = map(object({
    metric        = string
    resource_type = optional(string, "cloud_run_revision")
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for e in values(var.log_events) : can(regex("^[a-zA-Z_:][a-zA-Z0-9_:]*$", e.metric)) && try(length(e.resource_type) > 0, false)])
    error_message = "log_events metric must be a PromQL metric name, and resource_type must not be empty."
  }
}

variable "dependencies" {
  description = "Outgoing calls: a PromQL histogram name in seconds, without _count or _bucket, and the label naming the callee; null for none. selector adds label matchers. The defaults match the OpenTelemetry HTTP client metric."
  type = object({
    metric   = optional(string, "http_client_request_duration_seconds")
    label    = optional(string, "server_address")
    selector = optional(string, "")
  })
  default = null
}

variable "tool_calls" {
  description = "Tool calls of an agent or tool server: a PromQL counter name, the label naming the tool and the matcher that selects failed calls; null for none."
  type = object({
    metric         = string
    tool_label     = string
    error_selector = optional(string, "outcome=\"error\"")
  })
  default = null
}

variable "browser_errors_query" {
  description = "PromQL for errors seen in browsers, for a frontend; null for none. Use $__interval as the window."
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
      query            PromQL returning a number per series; the comparison goes in op and threshold
      op               gt (default) or lt
      priority         1 outage, 2 needs work today, 3 worth a look, 4 informational; default 3
      for_minutes      how long it must stay true; default 0
      no_data          ok (default), or alert for a heartbeat, whose silence is the fault
      slow             true evaluates every 5 minutes instead of 1, for windows of 6 hours and more
    Alert on everything but the good outcomes (outcome!="ok"), so a new failure alerts without an edit.
    Never set a threshold the service crosses on a normal day.
  EOT
  type = map(object({
    title       = string
    summary     = string
    action      = string
    query       = string
    threshold   = number
    op          = optional(string, "gt")
    priority    = optional(number, 3)
    for_minutes = optional(number, 0)
    no_data     = optional(string, "ok")
    slow        = optional(bool, false)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for a in values(var.alerts) : alltrue([for s in [a.title, a.summary, a.action, a.query] : length(trimspace(s)) > 0])])
    error_message = "alerts need a title, a summary, an action and a query."
  }

  validation {
    condition     = alltrue([for a in values(var.alerts) : try(contains(["gt", "lt"], a.op) && contains(["ok", "alert"], a.no_data) && contains([1, 2, 3, 4], a.priority) && a.for_minutes >= 0, false)])
    error_message = "alerts op must be gt or lt, no_data ok or alert, priority 1 to 4 and for_minutes 0 or more."
  }

  # A missing series never satisfies lt, so a heartbeat that ignores silence can never fire.
  validation {
    condition     = alltrue([for a in values(var.alerts) : try(a.op != "lt" || a.no_data == "alert", false)])
    error_message = "alerts with op = \"lt\" need no_data = \"alert\": when the thing stops completely there is no value left to compare."
  }
}

variable "panels" {
  description = "Further dashboard groups, placed after the built-in ones. Each query has a PromQL expr and a legend, where {{label}} names a label. type is timeseries (default), bars, stat, or top for a ranked list. Use $__interval as the window, or $window (the period chosen at the top of the dashboard) for stat and top. unit is a Grafana unit id."
  type = list(object({
    title = string
    panels = list(object({
      title       = string
      description = optional(string, "")
      type        = optional(string, "timeseries")
      unit        = optional(string, "short")
      queries = list(object({
        expr   = string
        legend = optional(string, "")
      }))
    }))
  }))
  default  = []
  nullable = false

  validation {
    condition     = alltrue(flatten([for g in var.panels : [for p in g.panels : contains(["timeseries", "bars", "stat", "top"], p.type) && length(p.queries) > 0 && length(p.queries) <= 6]]))
    error_message = "panels type must be timeseries, bars, stat or top, with one to six queries."
  }
}
