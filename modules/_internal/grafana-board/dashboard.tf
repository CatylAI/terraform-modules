# Three steps: the panels each section has, their positions, and their JSON.

locals {
  # Text goes above a section's charts and tables below them, each across the full width. Charts share
  # rows of two or three, and a last row that is short is stretched to fill the width.
  above = ["text"]
  below = ["matrix", "logs"]
  sections = [for s in [for g in var.sections : {
    title  = g.title
    top    = [for b in g.blocks : b if contains(keys(var.panels), b) && contains(local.above, try(var.panels[b].type, ""))]
    tiles  = [for b in g.blocks : b if contains(keys(var.panels), b) && !contains(concat(local.above, local.below), try(var.panels[b].type, ""))]
    bottom = [for b in g.blocks : b if contains(keys(var.panels), b) && contains(local.below, try(var.panels[b].type, ""))]
  }] : merge(s, { columns = length(s.tiles) == 4 ? 2 : 3 }) if length(s.top) + length(s.tiles) + length(s.bottom) > 0]

  tile_height = 8
  heights = [for s in local.sections : 1 +
    sum(concat([0], [for b in s.top : var.panels[b].height])) +
    ceil(length(s.tiles) / s.columns) * local.tile_height +
    length(s.bottom) * local.tile_height
  ]
  tops = [for i, s in local.sections : sum(concat([0], slice(local.heights, 0, i)))]

  shown = merge(flatten([for i, s in local.sections : [
    { for j, b in s.top : b => {
      x = 0, w = 24, h = var.panels[b].height
      y = local.tops[i] + 1 + sum(concat([0], [for above in slice(s.top, 0, j) : var.panels[above].height]))
    } },
    { for j, b in s.tiles : b => {
      # The last row holds what is left over: 1, 2 or 3 tiles.
      w = 24 / (floor(j / s.columns) == floor((length(s.tiles) - 1) / s.columns) ? length(s.tiles) - floor(j / s.columns) * s.columns : s.columns)
      x = (j % s.columns) * 24 / (floor(j / s.columns) == floor((length(s.tiles) - 1) / s.columns) ? length(s.tiles) - floor(j / s.columns) * s.columns : s.columns)
      y = local.tops[i] + 1 + sum(concat([0], [for b in s.top : var.panels[b].height])) + floor(j / s.columns) * local.tile_height
      h = local.tile_height
    } },
    { for j, b in s.bottom : b => {
      x = 0, w = 24, h = local.tile_height
      y = local.tops[i] + 1 + sum(concat([0], [for b in s.top : var.panels[b].height])) + (ceil(length(s.tiles) / s.columns) + j) * local.tile_height
    } },
  ]])...)

  ref_ids = split("", "ABCDEFGHIJKLMNOPQRSTUVWXYZ")

  datasource_ref = { type = var.datasource.type, uid = var.datasource.uid }

  targets = { for b in keys(local.shown) : b => [for i, q in var.panels[b].queries : merge(
    { refId = local.ref_ids[i], datasource = local.datasource_ref },
    { for k, v in {
      queryType   = "promQL"
      promQLQuery = { projectName = var.datasource.project_id, expr = q.expr, step = "$__interval" }
    } : k => v if var.datasource.type == "stackdriver" },
    { for k, v in {
      expr       = q.expr
      editorMode = "code"
      range      = true
      instant    = false
      interval   = ""
    } : k => v if var.datasource.type == "prometheus" },
  )] }

  # Google's data source ignores legend formats, so series are named by a field override per query,
  # which works for both: {{label}} becomes $${__field.labels.label}.
  names = { for b in keys(local.shown) : b => [for i, q in var.panels[b].queries : {
    matcher    = { id = "byFrameRefID", options = local.ref_ids[i] }
    properties = [{ id = "displayName", value = replace(q.legend, "/\\{\\{\\s*([A-Za-z0-9_]+)\\s*\\}\\}/", "$${__field.labels.$1}") }]
  } if q.legend != ""] }

  # Colour carries meaning only for outcomes, and the same one everywhere.
  outcome_colors = [for pattern, color in {
    "/^2(xx|00|\\d\\d)$|succeeded$/"                                   = "green"
    "/^3(xx|00|\\d\\d)$/"                                              = "blue"
    "/^4(xx|00|\\d\\d)$/"                                              = "yellow"
    "/^5(xx|00|\\d\\d)$|[Ff]ailed|^(ERROR|CRITICAL|ALERT|EMERGENCY)$/" = "red"
    } : {
    matcher    = { id = "byRegexp", options = pattern }
    properties = [{ id = "color", value = { mode = "fixed", fixedColor = color } }]
  }]

  limits = { for b in keys(local.shown) : b => concat(
    [{ color = "green", value = null }],
    [for v in var.panels[b].warn[*] : { color = "yellow", value = v }],
    [for v in var.panels[b].crit[*] : { color = "red", value = v }],
  ) }

  bodies = { for b, at in local.shown : b => merge(
    {
      id          = local.panel_ids[b]
      title       = var.panels[b].title
      description = var.panels[b].description
      gridPos     = at
      type = lookup({
        bars = "timeseries", top = "bargauge", matrix = "table"
      }, var.panels[b].type, var.panels[b].type)
    },
    # A total needs one number, not one per point: read the last few minutes only. Grafana drops this
    # override for a fixed range in the past, and the last point is then the end of that range.
    { for k, v in { timeFrom = "15m", hideTimeOverride = true } : k => v if contains(["stat", "top", "matrix"], var.panels[b].type) },
    { for k, v in { datasource = local.datasource_ref, targets = local.targets[b], interval = "5m" } : k => v if contains(["stat", "timeseries", "bars", "top", "matrix"], var.panels[b].type) },
    { for k, v in {
      fieldConfig = {
        defaults = {
          unit       = var.panels[b].unit
          min        = 0
          thresholds = { mode = "absolute", steps = local.limits[b] }
          color      = { mode = "palette-classic" }
          custom = {
            drawStyle = var.panels[b].type == "bars" ? "bars" : "line"
            # A gap is a gap: joining it up would draw traffic that never came.
            spanNulls         = false
            fillOpacity       = var.panels[b].type == "bars" ? 60 : 8
            showPoints        = "auto"
            stacking          = { mode = var.panels[b].type == "bars" ? "normal" : "none", group = "A" }
            thresholdsStyle   = { mode = length(local.limits[b]) > 1 ? "line" : "off" }
            axisSoftMin       = 0
            lineInterpolation = "linear"
          }
        }
        overrides = concat(local.names[b], local.outcome_colors)
      }
      options = {
        legend  = { displayMode = "list", placement = "bottom", showLegend = true }
        tooltip = { mode = "multi", sort = "desc" }
      }
    } : k => v if contains(["timeseries", "bars"], var.panels[b].type) },
    { for k, v in {
      fieldConfig = {
        defaults = {
          unit       = var.panels[b].unit
          decimals   = var.panels[b].unit == "percent" ? 2 : null
          thresholds = { mode = "absolute", steps = local.limits[b] }
          color      = { mode = "thresholds" }
        }
        overrides = concat(local.names[b], [for i, q in var.panels[b].queries : {
          matcher = { id = "byFrameRefID", options = local.ref_ids[i] }
          properties = [{ id = "thresholds", value = { mode = "absolute", steps = [
            { color = "red", value = null }, { color = "green", value = q.floor },
          ] } }]
        } if q.floor != null])
      }
      options = {
        reduceOptions = { calcs = ["lastNotNull"], fields = "", values = false }
        colorMode     = length(local.limits[b]) > 1 || anytrue([for q in var.panels[b].queries : q.floor != null]) ? "value" : "none"
        graphMode     = "none"
        textMode      = "auto"
        orientation   = "auto"
      }
    } : k => v if var.panels[b].type == "stat" },
    { for k, v in {
      fieldConfig = {
        defaults = {
          unit       = var.panels[b].unit
          min        = 0
          thresholds = { mode = "absolute", steps = [{ color = "blue", value = null }] }
          color      = { mode = "thresholds" }
        }
        overrides = local.names[b]
      }
      options = {
        reduceOptions = { calcs = ["lastNotNull"], fields = "", values = false }
        displayMode   = "basic"
        orientation   = "horizontal"
        valueMode     = "text"
        namePlacement = "left"
        text          = { titleSize = 13, valueSize = 14 }
        showUnfilled  = false
        textMode      = "value_and_name" # otherwise a lone bar has no name
      }
    } : k => v if var.panels[b].type == "top" },
    { for k, v in {
      fieldConfig = { defaults = { decimals = 1 }, overrides = [{
        matcher    = { id = "byRegexp", options = "/^(Requests|Failed)$/" }
        properties = [{ id = "decimals", value = 0 }]
      }] }
      options = { showHeader = true, sortBy = [{ displayName = "Requests", desc = true }] }
      transformations = [
        { id = "reduce", options = { reducers = ["lastNotNull"], labelsToFields = true, mode = "seriesToRows" } },
        { id = "groupingToMatrix", options = { columnField = "measure", rowField = var.panels[b].row, valueField = "Last *", emptyValue = "null" } },
        { id = "organize", options = {
          indexByName  = { "${var.panels[b].row}\\measure" = 0, Requests = 1, Failed = 2, "Failed (%)" = 3, "p95 (ms)" = 4 }
          renameByName = { "${var.panels[b].row}\\measure" = "Version" }
        } },
      ]
    } : k => v if var.panels[b].type == "matrix" },
    { for k, v in { options = { mode = "markdown", content = var.panels[b].text } } : k => v if var.panels[b].type == "text" },
    { for k, v in { options = {
      # Selected by label, so an alert another root defines for this service is listed too.
      alertInstanceLabelFilter = "{service=\"${var.title}\"}"
      stateFilter              = { firing = true, pending = true, recovering = true, noData = true, error = true, normal = false }
      viewMode                 = "list"
      groupMode                = "default"
      sortOrder                = 1
      maxItems                 = 20
      alertName                = ""
      dashboardAlerts          = false
    } } : k => v if var.panels[b].type == "alertlist" },
    { for k, v in {
      datasource = { type = "googlecloud-logging-datasource", uid = var.datasource.logs_uid }
      targets = [{
        refId      = "A"
        datasource = { type = "googlecloud-logging-datasource", uid = var.datasource.logs_uid }
        projectId  = var.panels[b].project_id
        queryText  = var.panels[b].filter
      }]
      options = { showTime = true, wrapLogMessage = true, sortOrder = "Descending", enableLogDetails = true, dedupStrategy = "none" }
    } : k => v if var.panels[b].type == "logs" },
  ) }

  dashboard = {
    uid           = local.dashboard_uid
    title         = var.title
    description   = "Managed by Terraform. An edit made here is overwritten by the next apply."
    tags          = [for k in ["component", "environment", "tenant"] : "${k}:${var.labels[k]}" if contains(keys(var.labels), k)]
    timezone      = "browser"
    editable      = false
    graphTooltip  = 1
    refresh       = "1m"
    schemaVersion = 41
    time          = { from = "now-6h", to = "now" }
    templating = { list = [{
      name    = "window"
      label   = "Totals over"
      type    = "interval"
      query   = "1h,6h,24h,7d,30d"
      auto    = false
      refresh = 2
      current = { selected = true, text = "24h", value = "24h" }
      options = [for w in ["1h", "6h", "24h", "7d", "30d"] : { selected = w == "24h", text = w, value = w }]
    }] }
    links = [{ title = "Runbook", type = "link", icon = "doc", url = var.runbook_url, targetBlank = true, tooltip = "", tags = [] }]
    panels = concat(flatten([for i, s in local.sections : concat(
      [jsonencode({ id = 100 + i, type = "row", title = s.title, collapsed = false, gridPos = { x = 0, y = local.tops[i], w = 24, h = 1 }, panels = [] })],
      [for b in concat(s.top, s.tiles, s.bottom) : jsonencode(local.bodies[b])],
    )]))
  }

  # The panels differ in shape, which a Terraform list cannot hold, so they are joined as text.
  dashboard_json = replace(
    jsonencode(merge(local.dashboard, { panels = "PANELS" })),
    "\"PANELS\"",
    "[${join(",", local.dashboard.panels)}]",
  )
}

resource "grafana_dashboard" "this" {
  count = var.enabled ? 1 : 0

  folder      = local.folder_uid
  overwrite   = false
  message     = "terraform"
  config_json = local.dashboard_json
}
