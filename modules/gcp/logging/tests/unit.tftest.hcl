mock_provider "google" {
  mock_resource "google_logging_project_bucket_config" {
    override_during = plan
    defaults        = { id = "projects/acme-prod/locations/global/buckets/b" }
  }
}

variables {
  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "logs"
  project_id = "acme-prod"
}

run "defaults" {
  command = plan

  assert {
    condition     = length(google_logging_project_bucket_config.default) == 0
    error_message = "_Default is left alone: taking it over could shorten its retention without the plan saying so."
  }
  assert {
    condition     = length(google_logging_project_exclusion.this) + length(google_logging_project_bucket_config.this) + length(google_logging_project_sink.bucket) + length(google_logging_metric.this) == 0
    error_message = "nothing is dropped, copied or counted unless asked for."
  }
}

run "exclusions_keep_problems" {
  command = plan
  variables {
    exclusions = {
      probes = { description = "Probes.", filter = "a=1 OR b=2" }
      debug  = { description = "Debug.", filter = "severity=DEBUG", percent = 90 }
    }
  }

  assert {
    condition     = google_logging_project_exclusion.this["probes"].filter == "(a=1 OR b=2) AND severity<WARNING" && google_logging_project_exclusion.this["probes"].name == "acme-prod-orders-logs-probes"
    error_message = "a whole exclusion must still keep warnings and errors, whatever the filter's own operators."
  }
  assert {
    condition     = google_logging_project_exclusion.this["debug"].filter == "(severity=DEBUG) AND severity<WARNING AND sample(insertId, 0.9)"
    error_message = "percent must become the share that is dropped."
  }
}

run "buckets" {
  command = plan
  variables {
    buckets = {
      audit  = { description = "Audit.", filter = "x=1", retention_days = 365, location = "us-east1", analytics = true, kms_key_name = "projects/p/locations/us-east1/keyRings/r/cryptoKeys/k" }
      errors = { description = "Errors.", filter = "severity>=ERROR", retention_days = 90, exclusive = false }
    }
  }

  assert {
    condition     = google_logging_project_bucket_config.this["audit"].retention_days == 365 && google_logging_project_bucket_config.this["audit"].enable_analytics == true && google_logging_project_bucket_config.this["audit"].cmek_settings[0].kms_key_name == "projects/p/locations/us-east1/keyRings/r/cryptoKeys/k" && length(google_logging_project_bucket_config.this["errors"].cmek_settings) == 0
    error_message = "each bucket gets its own retention, analytics and key."
  }
  assert {
    condition     = alltrue([for b in google_logging_project_bucket_config.this : b.deletion_policy == "PREVENT"])
    error_message = "a bucket and its logs must be protected by default."
  }
  assert {
    condition     = google_logging_project_sink.bucket["audit"].destination == "logging.googleapis.com/projects/acme-prod/locations/global/buckets/b" && google_logging_project_sink.bucket["audit"].filter == "x=1" && google_logging_project_sink.bucket["audit"].unique_writer_identity == true
    error_message = "each bucket needs a sink that feeds it."
  }
  assert {
    condition     = join(",", keys(google_logging_project_exclusion.this)) == "moved-audit" && google_logging_project_exclusion.this["moved-audit"].filter == "x=1"
    error_message = "only an exclusive bucket's entries leave _Default, and all of them do, errors too."
  }
  assert {
    condition     = output.sink_names["audit"] == "acme-prod-orders-logs-audit" && length(output.bucket_ids) == 2
    error_message = "the outputs must name each bucket and sink."
  }
}

run "protection_can_be_lifted" {
  command = plan
  variables {
    buckets             = { errors = { description = "Errors.", filter = "severity>=ERROR", retention_days = 90 } }
    deletion_protection = { enabled = false }
  }

  assert {
    condition     = google_logging_project_bucket_config.this["errors"].deletion_policy == "DELETE"
    error_message = "a teardown lifts the protection first."
  }
}

run "metrics" {
  command = plan
  variables {
    metrics = {
      payment_refused = { description = "Refused.", filter = "x=1", labels = { reason = "EXTRACT(jsonPayload.reason)" } }
      import_seconds  = { description = "Seconds.", filter = "y=1", value_extractor = "EXTRACT(jsonPayload.seconds)", unit = "s" }
    }
  }

  assert {
    condition     = google_logging_metric.this["payment_refused"].metric_descriptor[0].value_type == "INT64" && google_logging_metric.this["payment_refused"].metric_descriptor[0].metric_kind == "DELTA" && one(google_logging_metric.this["payment_refused"].metric_descriptor[0].labels).key == "reason"
    error_message = "a metric without a value counts lines, with its labels declared."
  }
  assert {
    condition     = google_logging_metric.this["import_seconds"].metric_descriptor[0].value_type == "DISTRIBUTION" && google_logging_metric.this["import_seconds"].metric_descriptor[0].unit == "s"
    error_message = "a measured value must be a distribution, so percentiles work."
  }
  assert {
    condition     = output.metric_promql_names["payment_refused"] == "logging_googleapis_com:user_payment_refused"
    error_message = "the output must be the name PromQL uses."
  }
}

run "adopts_an_existing_prefix_and_default" {
  command = plan
  variables {
    name_override          = "old"
    default_retention_days = 90
    exclusions             = { probes = { description = "Probes.", filter = "a=1" } }
  }

  assert {
    condition     = google_logging_project_bucket_config.default[0].bucket_id == "_Default" && google_logging_project_bucket_config.default[0].location == "global" && google_logging_project_bucket_config.default[0].retention_days == 90 && google_logging_project_exclusion.this["probes"].name == "old-probes"
    error_message = "a retention takes _Default over, and name_override replaces the prefix."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables {
    enabled    = false
    exclusions = { probes = { description = "Probes.", filter = "a=1" } }
    buckets    = { errors = { description = "Errors.", filter = "severity>=ERROR", retention_days = 90 } }
    metrics    = { refused = { description = "Refused.", filter = "x=1" } }
  }

  assert {
    condition     = length(google_logging_project_bucket_config.default) + length(google_logging_project_exclusion.this) + length(google_logging_project_bucket_config.this) + length(google_logging_project_sink.bucket) + length(google_logging_metric.this) + length(output.metric_promql_names) + length(output.bucket_ids) + length(output.sink_names) == 0
    error_message = "enabled = false must create nothing and return nothing."
  }
}

run "rejects_project" {
  command = plan
  variables {
    project_id = "Bad"
  }
  expect_failures = [var.project_id]
}

run "rejects_endless_retention" {
  command = plan
  variables {
    default_retention_days = 3651
  }
  expect_failures = [var.default_retention_days]
}

run "rejects_empty_exclusion" {
  command = plan
  variables {
    exclusions = { a = { description = "D.", filter = " " } }
  }
  expect_failures = [var.exclusions]
}

run "rejects_exclusion_percent" {
  command = plan
  variables {
    exclusions = { a = { description = "D.", filter = "x=1", percent = 0 } }
  }
  expect_failures = [var.exclusions]
}

run "rejects_exclusion_that_a_bucket_would_replace" {
  command = plan
  variables {
    exclusions = { moved-audit = { description = "D.", filter = "x=1" } }
    buckets    = { audit = { description = "D.", filter = "y=1", retention_days = 30 } }
  }
  expect_failures = [var.exclusions]
}

run "keeps_a_moved_key_no_bucket_uses" {
  command = plan
  variables {
    exclusions = { moved-audit = { description = "D.", filter = "x=1" } }
    buckets    = { audit = { description = "D.", filter = "y=1", retention_days = 30, exclusive = false } }
  }

  assert {
    condition     = google_logging_project_exclusion.this["moved-audit"].filter == "(x=1) AND severity<WARNING"
    error_message = "the key is taken only by an exclusive bucket of that name."
  }
}

run "rejects_bucket_key" {
  command = plan
  variables {
    buckets = { "A b" = { description = "D.", filter = "x=1", retention_days = 30 } }
  }
  expect_failures = [var.buckets]
}

run "rejects_bucket_retention" {
  command = plan
  variables {
    buckets = { a = { description = "D.", filter = "x=1", retention_days = 0 } }
  }
  expect_failures = [var.buckets]
}

run "rejects_key_on_a_global_bucket" {
  command = plan
  variables {
    buckets = { a = { description = "D.", filter = "x=1", retention_days = 30, kms_key_name = "k" } }
  }
  expect_failures = [var.buckets]
}

run "rejects_metric_name" {
  command = plan
  variables {
    metrics = { "a-b" = { description = "D.", filter = "x=1" } }
  }
  expect_failures = [var.metrics]
}

run "rejects_metric_label_extractor" {
  command = plan
  variables {
    metrics = { a = { description = "D.", filter = "x=1", labels = { reason = "jsonPayload.reason" } } }
  }
  expect_failures = [var.metrics]
}

run "rejects_metric_label_that_is_an_id" {
  command = plan
  variables {
    metrics = { a = { description = "D.", filter = "x=1", labels = { user_id = "EXTRACT(jsonPayload.user)" } } }
  }
  expect_failures = [var.metrics]
}
