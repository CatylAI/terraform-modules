variable "service_kind" {
  description = "What the service is: api, tool-server, agent, gateway or frontend. Orders the dashboard, because the signals that matter differ by kind."
  type        = string
  nullable    = false

  validation {
    condition     = contains(["api", "tool-server", "agent", "gateway", "frontend"], var.service_kind)
    error_message = "service_kind must be api, tool-server, agent, gateway or frontend."
  }
}

variable "slo" {
  description = <<-EOT
    The availability objective and the shape of its burn-rate alerts:
      target_pct              share of requests that must succeed, 93.1 to 99.999
      window_days             rolling window: 28 or 30, which the burn rates are made for
      low_traffic             true for a service with less than a few hundred requests an hour
      min_failures            failures a tier needs before it fires; raises the built-in floor, never lowers it
      longest_window_hours    longest window the backend can evaluate for a burn-rate alert
  EOT
  type = object({
    target_pct           = number
    window_days          = number
    low_traffic          = bool
    min_failures         = optional(number, 1)
    longest_window_hours = optional(number, 72)
  })
  nullable = false

  # Below 93.1 the 14.4x tier needs an error ratio above 100%, so the fast page could never fire. Above
  # 99.999 there is no usable budget and the low-traffic thresholds round to zero.
  validation {
    condition     = var.slo.target_pct >= 93.1 && var.slo.target_pct <= 99.999
    error_message = "slo.target_pct must be between 93.1 and 99.999. Below that the fast burn alert can never fire; above it there is no error budget to burn."
  }

  validation {
    condition     = contains([28, 30], var.slo.window_days)
    error_message = "slo.window_days must be 28 or 30. The burn rates spend the intended share of the budget only over about a month."
  }

  validation {
    condition     = var.slo.min_failures >= 1 && floor(var.slo.min_failures) == var.slo.min_failures
    error_message = "slo.min_failures must be a whole number of at least 1."
  }

  validation {
    condition     = contains([48, 72], var.slo.longest_window_hours)
    error_message = "slo.longest_window_hours must be 48 or 72."
  }
}

variable "routing" {
  description = "Highest priority number that pages a person, and highest that posts to the team channel. Priorities run from 1 (outage) to 4 (informational). reach caps both: page (the default) allows everything, post never pages, none tells nobody."
  type = object({
    reach        = optional(string, "page")
    page_up_to   = optional(number, 1)
    notify_up_to = optional(number, 2)
  })
  default  = {}
  nullable = false

  validation {
    condition     = contains([1, 2], var.routing.page_up_to) && contains([1, 2, 3, 4], var.routing.notify_up_to)
    error_message = "routing.page_up_to must be 1 or 2, and routing.notify_up_to 1 to 4."
  }

  validation {
    condition     = contains(["page", "post", "none"], var.routing.reach)
    error_message = "routing.reach must be page, post or none."
  }

  validation {
    condition     = var.routing.notify_up_to >= var.routing.page_up_to
    error_message = "routing.notify_up_to must be at least routing.page_up_to: a page with no channel post leaves responders nowhere to talk about it."
  }
}
