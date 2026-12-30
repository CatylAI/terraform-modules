variable "sections" {
  description = "Sections in order, each a title and its panels' keys. A key with no panel is skipped, and so is a section left with none."
  type        = list(object({ title = string, blocks = list(string) }))
  nullable    = false
}

variable "panels" {
  description = "Type of each panel by key, and the height of a text panel in rows."
  type        = map(object({ type = string, height = number }))
  nullable    = false
}

variable "heading_height" {
  description = "Rows a section's heading takes."
  type        = number
  default     = 1
  nullable    = false
}
