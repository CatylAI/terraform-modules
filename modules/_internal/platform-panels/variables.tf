variable "alert_list" {
  description = "Include the panel that lists the platform's alerts, for a backend that has them."
  type        = bool
  nullable    = false
}

variable "canary_query" {
  description = "PromQL that always returns something while metrics can be read. When it returns nothing, or fails, every other alert is blind, so this one fires at priority 1. The default counts Cloud Run's log entries. Google refuses a query on a metric of several resource types that does not name one with monitored_resource."
  type        = string
  default     = "sum(increase(logging_googleapis_com:log_entry_count{monitored_resource=\"cloud_run_revision\"}[30m]))"
  nullable    = false
}

variable "projects" {
  description = "Projects whose Cloud Run services and Cloud SQL databases are compared on the dashboard. Empty shows every project in the metrics scope."
  type        = list(string)
  default     = []
  nullable    = false
}

variable "log_sinks" {
  description = "Log sinks whose export must not fail, keyed by a stable name. The value is the sink's name. Each gets a priority 2 alert when an entry cannot be delivered."
  type        = map(string)
  default     = {}
  nullable    = false
}

variable "nat_gateways" {
  description = "Cloud NAT gateways, keyed by a stable name. The value is the gateway's name. Each gets a priority 2 alert when it drops traffic for want of ports: new outgoing connections then fail at random."
  type        = map(string)
  default     = {}
  nullable    = false
}

variable "collector" {
  description = <<-EOT
    OpenTelemetry Collector that forwards the services' telemetry; null for none:
      selector          PromQL label matchers that find its own metrics, such as job="otel-collector"
      prometheus_suffixes  true when it adds _total and _seconds to names, which it does only with
                        without_type_suffix and without_units both set to false
      failed_pct        share of data it may fail to send before the priority 2 alert
      queue_pct         how full its sending queue may get before the priority 2 alert
    It also gets a priority 1 alert when its metrics stop. Turn on its internal metrics first.
  EOT
  type = object({
    selector            = string
    prometheus_suffixes = optional(bool, false)
    queue_pct           = optional(number, 80)
  })
  default = null
}
