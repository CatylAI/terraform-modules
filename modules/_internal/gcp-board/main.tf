# Draws one dashboard as Cloud Monitoring's JSON, for the public modules that decide what goes on it
# (gcp/service-dashboard, gcp/platform-dashboard). How a panel is written for Google lives only here.

locals {
  # A scorecard shows one query, so a stat with several becomes a tile for each.
  split = { for k, p in var.panels : k => p.type == "stat" && length(p.queries) > 1 ? [
    for i, q in p.queries : { key = "${k}-${i}", panel = merge(p, { title = "${p.title}: ${q.legend}", queries = [q] }) }
  ] : [{ key = k, panel = p }] }
  panels   = merge([for tiles in values(local.split) : { for t in tiles : t.key => t.panel }]...)
  sections = [for s in var.sections : { title = s.title, blocks = flatten([for b in s.blocks : [for t in lookup(local.split, b, []) : t.key]]) }]

  # The callers' unit names are Grafana's; Google reads UCUM.
  units = { percent = "%", ms = "ms", s = "s", bytes = "By", Bps = "By/s", reqps = "1/s", short = "1" }

  # Google fills in $${__interval} with the chart's resolution, as Grafana does $__interval.
  queries = { for k, p in local.panels : k => [for q in p.queries : {
    source = {
      prometheusQuery = replace(replace(q.expr, "$__interval", "$${__interval}"), "$window", var.window)
      unitOverride    = lookup(local.units, p.unit, "1")
    }
    legend = replace(q.legend, "/\\{\\{\\s*([A-Za-z0-9_]+)\\s*\\}\\}/", "$${$1}")
    floor  = q.floor
  }] }
}

module "layout" {
  source = "../board-layout"

  heading_height = 1.5 # Google takes no heading below 3 of its own rows
  sections       = local.sections
  panels         = { for k, p in local.panels : k => { type = p.type, height = p.height } }
}

# Google leaves a field out when it stores the default, a threshold of 0 or an empty legend included, and adds an empty
# text style. Writing them any other way would show every dashboard as changed in every plan.
locals {
  widgets = { for k in keys(module.layout.shown) : k => merge(
    { title = replace(local.panels[k].title, "$window", var.window) },
    { for name, v in { xyChart = merge({
      dataSets = [for q in local.queries[k] : merge({
        timeSeriesQuery = q.source
        plotType        = local.panels[k].type == "bars" ? "STACKED_BAR" : "LINE"
        targetAxis      = "Y1"
      }, { for x in [q.legend] : "legendTemplate" => x if x != "" })]
      yAxis = { scale = "LINEAR" }
      },
      # Google draws a chart's thresholds in one color, so only the limit itself, not the early warning.
      { for v in local.panels[k].crit[*] : "thresholds" => [merge({ targetAxis = "Y1" }, { for x in [v] : "value" => x if x != 0 })] },
    ) } : name => v if contains(["timeseries", "bars"], local.panels[k].type) },
    { for q in local.panels[k].type == "stat" ? local.queries[k] : [] : "scorecard" => merge(
      { timeSeriesQuery = q.source, blankView = {} },
      { for name, v in { thresholds = concat(
        [for v in local.panels[k].warn[*] : merge({ color = "YELLOW", direction = "ABOVE" }, { for x in [v] : "value" => x if x != 0 })],
        [for v in local.panels[k].crit[*] : merge({ color = "RED", direction = "ABOVE" }, { for x in [v] : "value" => x if x != 0 })],
        [for v in q.floor[*] : merge({ color = "RED", direction = "BELOW" }, { for x in [v] : "value" => x if x != 0 })],
      ) } : name => v if length(v) > 0 },
    ) },
    { for name, v in { timeSeriesTable = {
      dataSets            = [for q in local.queries[k] : { timeSeriesQuery = q.source }]
      metricVisualization = local.panels[k].type == "top" ? "BAR" : "NUMBER"
    } } : name => v if contains(["top", "matrix"], local.panels[k].type) },
    { for name, v in { text = { content = local.panels[k].text, format = "MARKDOWN", style = {} } } : name => v if local.panels[k].type == "text" },
    { for name, v in { logsPanel = {
      filter        = local.panels[k].filter
      resourceNames = [for p in local.panels[k].project_id[*] : "projects/${p}"]
    } } : name => v if local.panels[k].type == "logs" },
    { for name, v in { incidentList = {} } : name => v if local.panels[k].type == "alertlist" },
  ) }

  # The shared layout is 24 columns wide and Google's grid 48, so every size doubles.
  tiles = flatten([for s in module.layout.sections : concat(
    [jsonencode(merge(
      { for name, v in { yPos = 2 * s.row } : name => v if v > 0 },
      { width = 48, height = 3, widget = { title = s.title, sectionHeader = {} } },
    ))],
    [for k in s.panels : jsonencode(merge(
      { for name, v in { xPos = 2 * module.layout.shown[k].x, yPos = 2 * module.layout.shown[k].y } : name => v if v > 0 },
      { width = 2 * module.layout.shown[k].w, height = 2 * module.layout.shown[k].h, widget = local.widgets[k] },
    ))],
  )])

  # The tiles differ in shape, which a Terraform list cannot hold, so they are joined as text.
  dashboard_json = replace(
    jsonencode({ displayName = var.title, labels = var.labels, mosaicLayout = { columns = 48, tiles = "TILES" } }),
    "\"TILES\"",
    "[${join(",", local.tiles)}]",
  )
}
