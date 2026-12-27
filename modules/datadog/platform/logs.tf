locals {
  indexes   = { for i in var.log_indexes : i.name => i if var.enabled }
  pipelines = { for k, p in var.log_pipelines : k => p if var.enabled }
  metrics   = { for k, m in var.log_metrics : k => m if var.enabled }
  scanner   = var.enabled ? var.sensitive_data[*] : []

  # One processor per filled-in input. The provider wants a block type for each.
  remappers = { for k, p in local.pipelines : k => [
    for r in [
      { kind = "date", title = "Date", sources = p.date_from },
      { kind = "status", title = "Status", sources = p.status_from },
      { kind = "service", title = "Service", sources = p.service_from },
      { kind = "message", title = "Message", sources = p.message_from },
      { kind = "trace", title = "Trace id", sources = p.trace_id_from },
      { kind = "span", title = "Span id", sources = p.span_id_from },
    ] : r if length(r.sources) > 0
  ] }
}

resource "datadog_logs_index" "this" {
  for_each = local.indexes

  name                                     = each.key
  retention_days                           = each.value.retention_days
  flex_retention_days                      = each.value.flex_days
  daily_limit                              = each.value.daily_limit
  disable_daily_limit                      = false
  daily_limit_warning_threshold_percentage = each.value.warning_pct
  tags                                     = local.labels

  filter {
    query = each.value.filter
  }

  # Only the first exclusion that matches a log applies.
  dynamic "exclusion_filter" {
    for_each = each.value.exclusions
    content {
      name       = exclusion_filter.value.name
      is_enabled = true
      filter {
        query       = exclusion_filter.value.filter
        sample_rate = exclusion_filter.value.share
      }
    }
  }

  # Deleting an index loses its logs, and Datadog never allows the name again. The provider has no
  # setting for this, so the refusal is literal (module-standard MS-5.4). The README shows the way out.
  lifecycle {
    prevent_destroy = true
  }
}

# The order is what makes the indexes a partition: a log stops at the first one that matches.
resource "datadog_logs_index_order" "this" {
  count = length(local.indexes) > 0 ? 1 : 0

  name    = local.title
  indexes = [for i in var.log_indexes : datadog_logs_index.this[i.name].name]
}

resource "datadog_logs_custom_pipeline" "this" {
  for_each = local.pipelines

  name       = each.key
  is_enabled = true
  tags       = local.labels

  filter {
    query = each.value.filter
  }

  dynamic "processor" {
    for_each = local.remappers[each.key]
    content {
      dynamic "date_remapper" {
        for_each = processor.value.kind == "date" ? [1] : []
        content {
          name       = processor.value.title
          is_enabled = true
          sources    = processor.value.sources
        }
      }
      dynamic "status_remapper" {
        for_each = processor.value.kind == "status" ? [1] : []
        content {
          name       = processor.value.title
          is_enabled = true
          sources    = processor.value.sources
        }
      }
      dynamic "service_remapper" {
        for_each = processor.value.kind == "service" ? [1] : []
        content {
          name       = processor.value.title
          is_enabled = true
          sources    = processor.value.sources
        }
      }
      dynamic "message_remapper" {
        for_each = processor.value.kind == "message" ? [1] : []
        content {
          name       = processor.value.title
          is_enabled = true
          sources    = processor.value.sources
        }
      }
      dynamic "trace_id_remapper" {
        for_each = processor.value.kind == "trace" ? [1] : []
        content {
          name       = processor.value.title
          is_enabled = true
          sources    = processor.value.sources
        }
      }
      dynamic "span_id_remapper" {
        for_each = processor.value.kind == "span" ? [1] : []
        content {
          name       = processor.value.title
          is_enabled = true
          sources    = processor.value.sources
        }
      }
    }
  }

  dynamic "processor" {
    for_each = each.value.tags_from
    content {
      attribute_remapper {
        name                 = "Tag ${processor.key}"
        is_enabled           = true
        source_type          = "attribute"
        sources              = processor.value
        target_type          = "tag"
        target               = processor.key
        preserve_source      = true
        override_on_conflict = false
      }
    }
  }
}

resource "datadog_logs_metric" "this" {
  for_each = local.metrics

  name = each.value.name == null ? "logs.${each.key}" : each.value.name

  compute {
    aggregation_type    = each.value.measure == null ? "count" : "distribution"
    path                = each.value.measure
    include_percentiles = each.value.measure == null ? null : true
  }

  filter {
    query = each.value.filter
  }

  dynamic "group_by" {
    for_each = each.value.group_by
    content {
      tag_name = group_by.key
      path     = group_by.value
    }
  }
}

resource "datadog_sensitive_data_scanner_group" "this" {
  count = length(local.scanner)

  name         = local.title
  description  = "Managed by Terraform. Replaces sensitive data before it is stored."
  is_enabled   = true
  product_list = var.sensitive_data.products

  filter {
    query = var.sensitive_data.filter
  }
}

resource "datadog_sensitive_data_scanner_rule" "this" {
  for_each = merge([for s in local.scanner : s.rules]...)

  group_id            = datadog_sensitive_data_scanner_group.this[0].id
  name                = each.key
  description         = "Managed by Terraform (${local.title})."
  is_enabled          = true
  pattern             = each.value.pattern
  standard_pattern_id = each.value.standard_pattern_id
  excluded_namespaces = each.value.exclude
  priority            = each.value.priority
  tags                = ["sensitive_data:${each.key}"]

  dynamic "included_keyword_configuration" {
    for_each = length(each.value.keywords) > 0 ? [each.value.keywords] : []
    content {
      keywords        = included_keyword_configuration.value
      character_count = 30
    }
  }

  text_replacement {
    type               = { redact = "replacement_string", hash = "hash", none = "none" }[each.value.action]
    replacement_string = each.value.action == "redact" ? "[redacted]" : null
    # Saving the match would keep the very value this rule removes.
    should_save_match = false
  }
}
