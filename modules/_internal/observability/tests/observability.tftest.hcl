variables {
  service_kind = "api"
  slo          = { target_pct = 99.9, window_days = 30, low_traffic = false }
}

run "standard_tiers_match_the_sre_workbook" {
  command = plan

  assert {
    condition     = { for k, t in output.tiers : k => [t.burn_rate, t.long_minutes, t.short_minutes, t.budget_pct, t.priority] } == { page-fast = [14.4, 60, 5, 2, 1], page-slow = [6, 360, 30, 5, 1], ticket = [1, 4320, 360, 10, 2] }
    error_message = "the tiers must be Table 5-8: 14.4x/1h/5m, 6x/6h/30m and 1x/3d/6h, spending 2%, 5% and 10%."
  }
  assert {
    condition     = output.tiers["page-fast"].threshold_pct == 1.44 && output.tiers["page-slow"].threshold_pct == 0.6 && output.tiers["ticket"].threshold_pct == 0.1
    error_message = "a threshold is the burn rate times the error budget."
  }
}

run "short_backend_window_keeps_the_ticket_share" {
  command = plan
  variables {
    slo = { target_pct = 99.9, window_days = 30, low_traffic = false, longest_window_hours = 48 }
  }

  assert {
    condition     = output.tiers["ticket"].burn_rate == 1.5 && output.tiers["ticket"].long_minutes == 2880 && output.tiers["ticket"].short_minutes == 240 && output.tiers["ticket"].budget_pct == 10
    error_message = "a 48h cap must still spend 10% of the budget."
  }
}

run "every_short_window_is_a_twelfth" {
  command = plan

  assert {
    condition     = alltrue([for t in output.tiers : t.long_minutes == t.short_minutes * 12])
    error_message = "the short window must be a twelfth of the long one."
  }
}

run "low_traffic_tiers" {
  command = plan
  variables {
    slo = { target_pct = 99.5, window_days = 30, low_traffic = true }
  }

  assert {
    condition     = { for k, t in output.tiers : k => [t.burn_rate, t.long_minutes, t.short_minutes, t.priority] } == { page = [3, 4320, 360, 1], ticket = [1, 10080, 1440, 2] }
    error_message = "low-traffic tiers must be 3x/72h/6h and 1x/7d/24h."
  }
  assert {
    condition     = output.tiers["page"].min_failures == 5 && output.tiers["ticket"].min_failures == 2
    error_message = "one failure must not open a ticket, nor a handful of them page, whatever the traffic."
  }
}

run "caller_can_only_raise_the_floor" {
  command = plan
  variables {
    slo = { target_pct = 99.5, window_days = 30, low_traffic = true, min_failures = 3 }
  }

  assert {
    condition     = output.tiers["page"].min_failures == 5 && output.tiers["ticket"].min_failures == 3
    error_message = "min_failures raises a floor and never lowers it."
  }
}

run "only_an_outage_pages_by_default" {
  command = plan

  assert {
    condition     = [for p in ["1", "2", "3", "4"] : output.priorities[p].pages] == [true, false, false, false] && [for p in ["1", "2", "3", "4"] : output.priorities[p].notifies] == [true, true, false, false]
    error_message = "priority 1 pages, 1 and 2 post, 3 and 4 do neither."
  }
}

run "routing_can_be_widened" {
  command = plan
  variables {
    routing = { page_up_to = 2, notify_up_to = 3 }
  }

  assert {
    condition     = output.priorities["2"].pages && !output.priorities["3"].pages && output.priorities["3"].notifies
    error_message = "routing must be honoured."
  }
}

run "reach_caps_who_hears" {
  command = plan
  variables {
    routing = { reach = "post" }
  }

  assert {
    condition     = !anytrue([for p in output.priorities : p.pages]) && output.priorities["1"].notifies
    error_message = "reach = post must post an outage and page nobody."
  }
}

run "reach_none_is_silent" {
  command = plan
  variables {
    routing = { reach = "none" }
  }

  assert {
    condition     = !anytrue([for p in output.priorities : p.pages || p.notifies])
    error_message = "reach = none must tell nobody."
  }
}

run "rejects_unknown_reach" {
  command = plan
  variables { routing = { reach = "slack" } }
  expect_failures = [var.routing]
}

run "every_kind_opens_the_same_way" {
  command = plan
  variables {
    service_kind = "frontend"
  }

  assert {
    condition     = output.layout[0].title == "At a glance" && output.layout[1].title == "Releases" && output.layout[2].title == "Browser and CDN"
    error_message = "every dashboard opens with health, then releases."
  }
}

run "no_block_repeats_in_a_frontend" {
  command = plan
  variables {
    service_kind = "frontend"
  }

  assert {
    condition     = length(flatten([for g in output.layout : g.blocks])) == length(distinct(flatten([for g in output.layout : g.blocks])))
    error_message = "a block may appear once in a layout."
  }
}

run "no_block_repeats_in_a_tool_server" {
  command = plan
  variables {
    service_kind = "tool-server"
  }

  assert {
    condition     = length(flatten([for g in output.layout : g.blocks])) == length(distinct(flatten([for g in output.layout : g.blocks])))
    error_message = "a block may appear once in a layout."
  }
}

run "a_kind_hides_nothing" {
  command = plan
  variables {
    service_kind = "gateway"
  }

  assert {
    condition     = alltrue([for b in ["tool_calls", "database", "queue", "jobs", "browser_errors"] : contains(flatten([for g in output.layout : g.blocks]), b)])
    error_message = "a panel with data behind it must appear for every kind."
  }
  assert {
    condition     = length(flatten([for g in output.layout : g.blocks])) == length(distinct(flatten([for g in output.layout : g.blocks])))
    error_message = "a block may appear once in a layout."
  }
}

run "rejects_a_window_the_rates_do_not_fit" {
  command = plan
  variables { slo = { target_pct = 99.9, window_days = 7, low_traffic = false } }
  expect_failures = [var.slo]
}

run "rejects_unknown_kind" {
  command = plan
  variables { service_kind = "cron" }
  expect_failures = [var.service_kind]
}

run "rejects_target_with_no_budget" {
  command = plan
  variables { slo = { target_pct = 100, window_days = 30, low_traffic = false } }
  expect_failures = [var.slo]
}

run "rejects_target_the_fast_tier_cannot_reach" {
  command = plan
  variables { slo = { target_pct = 93, window_days = 30, low_traffic = false } }
  expect_failures = [var.slo]
}

run "rejects_odd_window" {
  command = plan
  variables { slo = { target_pct = 99.9, window_days = 14, low_traffic = false } }
  expect_failures = [var.slo]
}

run "rejects_fractional_floor" {
  command = plan
  variables { slo = { target_pct = 99.9, window_days = 30, low_traffic = true, min_failures = 0.5 } }
  expect_failures = [var.slo]
}

run "rejects_odd_backend_window" {
  command = plan
  variables { slo = { target_pct = 99.9, window_days = 30, low_traffic = false, longest_window_hours = 24 } }
  expect_failures = [var.slo]
}

run "rejects_paging_on_minor_priorities" {
  command = plan
  variables { routing = { page_up_to = 3, notify_up_to = 4 } }
  expect_failures = [var.routing]
}

run "rejects_page_without_a_post" {
  command = plan
  variables { routing = { page_up_to = 2, notify_up_to = 1 } }
  expect_failures = [var.routing]
}
