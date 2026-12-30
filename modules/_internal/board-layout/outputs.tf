output "sections" {
  description = "The sections that have panels: title, the row its heading takes, and its panels in reading order."
  value       = [for i, s in local.sections : { title = s.title, row = local.tops[i], panels = concat(s.top, s.tiles, s.bottom) }]
}

output "shown" {
  description = "Position of each panel that is shown: x, y, w and h in a grid 24 columns wide."
  value       = local.shown
}
