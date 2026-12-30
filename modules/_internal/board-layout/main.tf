# Where each panel goes on a dashboard 24 columns wide. Pure arithmetic, so every backend shows the same
# page (ADR-0037).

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
  heights = [for s in local.sections : var.heading_height +
    sum(concat([0], [for b in s.top : var.panels[b].height])) +
    ceil(length(s.tiles) / s.columns) * local.tile_height +
    length(s.bottom) * local.tile_height
  ]
  tops = [for i, s in local.sections : sum(concat([0], slice(local.heights, 0, i)))]

  shown = merge(flatten([for i, s in local.sections : [
    { for j, b in s.top : b => {
      x = 0, w = 24, h = var.panels[b].height
      y = local.tops[i] + var.heading_height + sum(concat([0], [for above in slice(s.top, 0, j) : var.panels[above].height]))
    } },
    { for j, b in s.tiles : b => {
      # The last row holds what is left over: 1, 2 or 3 tiles.
      w = 24 / (floor(j / s.columns) == floor((length(s.tiles) - 1) / s.columns) ? length(s.tiles) - floor(j / s.columns) * s.columns : s.columns)
      x = (j % s.columns) * 24 / (floor(j / s.columns) == floor((length(s.tiles) - 1) / s.columns) ? length(s.tiles) - floor(j / s.columns) * s.columns : s.columns)
      y = local.tops[i] + var.heading_height + sum(concat([0], [for b in s.top : var.panels[b].height])) + floor(j / s.columns) * local.tile_height
      h = local.tile_height
    } },
    { for j, b in s.bottom : b => {
      x = 0, w = 24, h = local.tile_height
      y = local.tops[i] + var.heading_height + sum(concat([0], [for b in s.top : var.panels[b].height])) + (ceil(length(s.tiles) / s.columns) + j) * local.tile_height
    } },
  ]])...)
}
