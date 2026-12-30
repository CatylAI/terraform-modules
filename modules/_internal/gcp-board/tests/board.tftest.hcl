variables {
  title  = "acme-uat-orders-api"
  labels = { component = "orders" }
  sections = [
    { title = "First", blocks = ["note", "alerts", "a", "b", "c", "table", "lines", "missing"] },
    { title = "Empty", blocks = ["missing"] },
    { title = "Second", blocks = ["d"] },
  ]
  panels = {
    note   = { type = "text", title = "Note", text = "hello", height = 3 }
    alerts = { type = "alertlist", title = "Alerts" }
    a      = { type = "stat", title = "A", unit = "percent", queries = [{ expr = "up", legend = "Up" }, { expr = "left", legend = "Left", floor = 0 }] }
    b      = { type = "bars", title = "B", unit = "reqps", queries = [{ expr = "sum by (code) (rate(x[$__interval]))", legend = "{{code}} of {{ total }}" }], warn = 1, crit = 2 }
    c      = { type = "top", title = "C, last $window", queries = [{ expr = "topk(10, increase(x[$window]))" }] }
    d      = { type = "timeseries", title = "D", unit = "furlongs", queries = [{ expr = "y" }, { expr = "z" }] }
    table  = { type = "matrix", title = "Table", row = "version", queries = [{ expr = "z" }] }
    lines  = { type = "logs", title = "Lines", filter = "severity>=ERROR", project_id = "acme-uat" }
  }
}

run "layout" {
  command = plan

  assert {
    condition     = jsondecode(output.dashboard_json).displayName == "acme-uat-orders-api" && jsondecode(output.dashboard_json).labels == { component = "orders" }
    error_message = "the dashboard carries its title and labels."
  }

  assert {
    condition     = [for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : "${t.widget.title}:${try(t.xPos, 0)},${try(t.yPos, 0)},${t.width},${t.height}"] == ["First:0,0,48,3", "Note:0,3,48,6", "Alerts:0,9,16,16", "A: Up:16,9,16,16", "A: Left:32,9,16,16", "B:0,25,24,16", "C, last 24h:24,25,24,16", "Table:0,41,48,16", "Lines:0,57,48,16", "Second:0,73,48,3", "D:0,76,48,16"]
    error_message = "the shared layout is doubled onto 48 columns, a stat with two queries becomes two tiles, and a heading is 3 rows."
  }
}

run "queries" {
  command = plan

  assert {
    condition     = one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget if t.widget.title == "B"]).xyChart.dataSets[0].timeSeriesQuery == { prometheusQuery = "sum by (code) (rate(x[$${__interval}]))", unitOverride = "1/s" }
    error_message = "the interval needs braces and the unit must be UCUM."
  }

  assert {
    condition     = one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget if t.widget.title == "C, last 24h"]).timeSeriesTable.dataSets[0].timeSeriesQuery.prometheusQuery == "topk(10, increase(x[24h]))"
    error_message = "the window must be filled in: Google has no picker for it."
  }

  assert {
    condition     = one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget if t.widget.title == "B"]).xyChart.dataSets[0].legendTemplate == "$${code} of $${total}"
    error_message = "a legend's labels must be written as Google does."
  }

  assert {
    condition     = [for q in one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget if t.widget.title == "D"]).xyChart.dataSets : "${q.plotType} ${q.timeSeriesQuery.unitOverride}"] == ["LINE 1", "LINE 1"] && one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget if t.widget.title == "B"]).xyChart.dataSets[0].plotType == "STACKED_BAR"
    error_message = "a graph has a line per query, bars are stacked, and an unknown unit is a plain number."
  }
}

run "limits" {
  command = plan

  assert {
    condition     = [for t in one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget if t.widget.title == "B"]).xyChart.thresholds : t.value] == [2]
    error_message = "a chart shows the limit itself, because Google draws all of them in one color."
  }

  assert {
    condition     = jsonencode(one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget if t.widget.title == "A: Left"]).scorecard.thresholds) == jsonencode([{ color = "RED", direction = "BELOW" }]) && !can(one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget if t.widget.title == "A: Up"]).scorecard.thresholds)
    error_message = "a floor turns only its own scorecard red, and one of 0 is left out, as Google stores it."
  }
}

run "scorecard_limits" {
  command = plan
  variables {
    sections = [{ title = "S", blocks = ["s"] }]
    panels   = { s = { type = "stat", title = "S1", warn = 1, crit = 2, queries = [{ expr = "x" }] } }
  }

  assert {
    condition     = [for t in one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget if t.widget.title == "S1"]).scorecard.thresholds : "${t.color} ${t.direction} ${t.value}"] == ["YELLOW ABOVE 1", "RED ABOVE 2"]
    error_message = "a scorecard shows the early warning and the limit."
  }
}

run "other_widgets" {
  command = plan

  assert {
    condition     = one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget if t.widget.title == "Note"]).text == { content = "hello", format = "MARKDOWN", style = {} }
    error_message = "text is Markdown, with the empty style Google stores."
  }

  assert {
    condition     = one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget if t.widget.title == "Lines"]).logsPanel.filter == "severity>=ERROR" && one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget if t.widget.title == "Lines"]).logsPanel.resourceNames[0] == "projects/acme-uat"
    error_message = "a log panel reads the service's own project."
  }

  assert {
    condition     = can(one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget if t.widget.title == "Alerts"]).incidentList)
    error_message = "a list of alerts is Google's incident list."
  }

  assert {
    condition     = one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget if t.widget.title == "C, last 24h"]).timeSeriesTable.metricVisualization == "BAR" && one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget if t.widget.title == "Table"]).timeSeriesTable.metricVisualization == "NUMBER"
    error_message = "a ranked list shows bars and a table numbers."
  }
}

# Google stores none of these, so writing one would show a change in every plan.
run "leaves_out_defaults" {
  command = plan
  variables {
    panels = {
      note = { type = "text", title = "Note", text = "hello", height = 3 }
      a    = { type = "stat", title = "A", warn = 0, crit = 0, queries = [{ expr = "up", floor = 0 }] }
      b    = { type = "bars", title = "B", crit = 0, queries = [{ expr = "x" }] }
      c    = { type = "stat", title = "C", queries = [{ expr = "x" }] }
    }
  }

  assert {
    condition     = length(regexall("\"(?:xPos|yPos|value)\":0[,}]|\"thresholds\":\\[\\]|\"legendTemplate\":\"\"|dividerBelow", output.dashboard_json)) == 0
    error_message = "a position or a limit of 0, an empty list of thresholds, an empty legend and a heading's missing divider must be left out."
  }

  assert {
    condition     = length(regexall("\"direction\":\"(?:ABOVE|BELOW)\"|\"targetAxis\":\"Y1\"}\\]", output.dashboard_json)) == 4
    error_message = "a limit of 0 still draws: only its value is left out."
  }
}

run "window" {
  command = plan
  variables {
    window = "7d"
  }

  assert {
    condition     = one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget if t.widget.title == "C, last 7d"]).timeSeriesTable.dataSets[0].timeSeriesQuery.prometheusQuery == "topk(10, increase(x[7d]))"
    error_message = "window sets the period in the query and in the title."
  }
}

run "rejects_panel_type" {
  command = plan
  variables {
    panels = { a = { type = "pie", title = "A" } }
  }
  expect_failures = [var.panels]
}
