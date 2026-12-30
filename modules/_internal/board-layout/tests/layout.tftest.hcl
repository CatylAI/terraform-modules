variables {
  sections = [
    { title = "First", blocks = ["note", "a", "b", "c", "table", "missing"] },
    { title = "Empty", blocks = ["missing"] },
    { title = "Second", blocks = ["d", "e", "f", "g"] },
  ]
  panels = {
    note = { type = "text", height = 3 }, table = { type = "matrix", height = 4 }
    a    = { type = "stat", height = 4 }, b = { type = "bars", height = 4 }, c = { type = "top", height = 4 }
    d    = { type = "bars", height = 4 }, e = { type = "bars", height = 4 }, f = { type = "bars", height = 4 }, g = { type = "bars", height = 4 }
  }
}

run "positions" {
  command = plan

  assert {
    condition     = output.sections == [{ title = "First", row = 0, panels = ["note", "a", "b", "c", "table"] }, { title = "Second", row = 20, panels = ["d", "e", "f", "g"] }]
    error_message = "text comes first and tables last, and a section or key with no panel is dropped."
  }

  assert {
    condition     = [for k in ["note", "a", "b", "c", "table"] : join(",", [for z in ["x", "y", "w", "h"] : output.shown[k][z]])] == ["0,1,24,3", "0,4,8,8", "8,4,8,8", "16,4,8,8", "0,12,24,8"]
    error_message = "three charts share a row."
  }

  assert {
    condition     = [for k in ["d", "e", "f", "g"] : join(",", [for z in ["x", "y", "w", "h"] : output.shown[k][z]])] == ["0,21,12,8", "12,21,12,8", "0,29,12,8", "12,29,12,8"]
    error_message = "four charts make two rows of two."
  }
}

run "taller_heading" {
  command = plan
  variables {
    heading_height = 1.5
  }

  assert {
    condition     = output.shown["note"].y == 1.5 && output.sections[1].row == 20.5
    error_message = "heading_height must push everything below it down."
  }
}
