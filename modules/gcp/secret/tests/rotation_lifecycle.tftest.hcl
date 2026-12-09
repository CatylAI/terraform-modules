# Rotation turned on for a container that already exists. The module ignores later changes to
# next_rotation_time (Secret Manager advances it); this proves the ignore does not swallow the
# first value when the rotation block is added to an existing container.
mock_provider "google" {}

variables {
  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "db-dsn"
  project_id = "acme-uat"
}

run "create_without_rotation" {
  command = apply

  assert {
    condition     = length(google_secret_manager_secret.this[0].rotation) == 0
    error_message = "rotation is off by default."
  }
}

run "turn_rotation_on_later" {
  command = plan
  variables {
    rotation = {
      enabled            = true
      period             = "2592000s"
      next_rotation_time = "2027-01-01T00:00:00Z"
      topic_id           = "projects/acme-uat/topics/secret-rotation"
    }
  }

  assert {
    condition     = google_secret_manager_secret.this[0].rotation[0].next_rotation_time == "2027-01-01T00:00:00Z" && google_secret_manager_secret.this[0].rotation[0].rotation_period == "2592000s"
    error_message = "enabling rotation on an existing container must send next_rotation_time, not keep the empty prior value."
  }
}

run "apply_rotation" {
  command = apply
  variables {
    rotation = {
      enabled            = true
      period             = "2592000s"
      next_rotation_time = "2027-01-01T00:00:00Z"
      topic_id           = "projects/acme-uat/topics/secret-rotation"
    }
  }
}

run "advanced_rotation_time_is_ignored" {
  command = plan
  variables {
    rotation = {
      enabled            = true
      period             = "2592000s"
      next_rotation_time = "2026-01-01T00:00:00Z"
      topic_id           = "projects/acme-uat/topics/secret-rotation"
    }
  }

  assert {
    condition     = google_secret_manager_secret.this[0].rotation[0].next_rotation_time == "2027-01-01T00:00:00Z"
    error_message = "a later next_rotation_time in config must not overwrite the one Secret Manager holds."
  }
}
