locals {
  outbox_metric_filters = {
    pending = {
      metric_name = "OutboxPending"
      value       = "$.pending"
    }
    leased = {
      metric_name = "OutboxLeased"
      value       = "$.leased"
    }
    dead = {
      metric_name = "OutboxDead"
      value       = "$.dead"
    }
    expired_leases = {
      metric_name = "OutboxExpiredLeases"
      value       = "$.expired_leases"
    }
    oldest_pending_age = {
      metric_name = "OutboxOldestPendingAgeSeconds"
      value       = "$.oldest_pending_age_seconds"
    }
  }

  worker_metric_filters = {
    cycle_claimed = {
      event       = "worker_cycle"
      metric_name = "WorkerCycleClaimed"
      value       = "$.claimed"
    }
    cycle_acknowledged = {
      event       = "worker_cycle"
      metric_name = "WorkerCycleAcknowledged"
      value       = "$.acknowledged"
    }
    cycle_deferred = {
      event       = "worker_cycle"
      metric_name = "WorkerCycleDeferred"
      value       = "$.deferred"
    }
    cycle_reconciliation_required = {
      event       = "worker_cycle"
      metric_name = "WorkerCycleReconciliationRequired"
      value       = "$.reconciliation_required"
    }
    cycle_failed = {
      event       = "worker_cycle_failed"
      metric_name = "WorkerCycleFailures"
      value       = "1"
    }
    error_categories = {
      event       = "worker_error_category"
      metric_name = "WorkerErrorCategories"
      value       = "$.count"
    }
    heartbeat = {
      event       = "worker_heartbeat"
      metric_name = "WorkerHeartbeats"
      value       = "1"
    }
    health_failed = {
      event       = "outbox_health_failed"
      metric_name = "OutboxHealthFailures"
      value       = "1"
    }
  }

  provider_webhook_metric_filters = {
    accepted = {
      pattern     = "\"provider_webhook_outcome outcome=accepted\""
      metric_name = "ProviderWebhookAccepted"
    }
    signature_rejected = {
      pattern     = "\"provider_webhook_outcome outcome=signature_rejected\""
      metric_name = "ProviderWebhookSignatureRejected"
    }
    account_scope_rejected = {
      pattern     = "\"provider_webhook_outcome outcome=account_scope_rejected\""
      metric_name = "ProviderWebhookAccountScopeRejected"
    }
    rate_limited = {
      pattern     = "\"provider_webhook_outcome outcome=rate_limited\""
      metric_name = "ProviderWebhookRateLimited"
    }
    admission_unavailable = {
      pattern     = "\"provider_webhook_outcome outcome=admission_unavailable\""
      metric_name = "ProviderWebhookFailures"
    }
    internal_error = {
      pattern     = "\"provider_webhook_outcome outcome=internal_error\""
      metric_name = "ProviderWebhookFailures"
    }
  }

  api_metric_filters = {
    rate_limit_rejected = {
      event       = "api_rate_limit_rejected"
      metric_name = "APIRateLimitRejected"
    }
    rate_limit_unavailable = {
      event       = "api_rate_limit_unavailable"
      metric_name = "APIRateLimitUnavailable"
    }
    authentication_rejected = {
      event       = "api_authentication_rejected"
      metric_name = "APIAuthenticationRejected"
    }
    request_failed = {
      event       = "api_request_failed"
      metric_name = "APIRequestFailures"
    }
  }
}

# These filters are enabled only with the opt-in provider/worker path. The
# application emits aggregate JSON fields and stable categories, never IDs.
resource "aws_cloudwatch_log_metric_filter" "outbox" {
  for_each = var.enable_live_twilio ? local.outbox_metric_filters : {}

  name           = "${local.name}-${each.key}"
  log_group_name = aws_cloudwatch_log_group.worker.name
  pattern        = "{ $.event = \"outbox_health\" }"

  metric_transformation {
    name          = each.value.metric_name
    namespace     = "${local.name}/Outbox"
    value         = each.value.value
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "worker" {
  for_each = var.enable_live_twilio ? local.worker_metric_filters : {}

  name           = "${local.name}-${each.key}"
  log_group_name = aws_cloudwatch_log_group.worker.name
  pattern        = "{ $.event = \"${each.value.event}\" }"

  metric_transformation {
    name          = each.value.metric_name
    namespace     = "${local.name}/Worker"
    value         = each.value.value
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "provider_webhook" {
  for_each = var.enable_live_twilio ? local.provider_webhook_metric_filters : {}

  name           = "${local.name}-provider-webhook-${each.key}"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = each.value.pattern

  metric_transformation {
    name          = each.value.metric_name
    namespace     = "${local.name}/Provider"
    value         = "1"
    default_value = 0
  }
}

# API admission metrics remain useful even while live Twilio is disabled.
resource "aws_cloudwatch_log_metric_filter" "api" {
  for_each = local.api_metric_filters

  name           = "${local.name}-${each.key}"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = "{ $.event = \"${each.value.event}\" }"

  metric_transformation {
    name          = each.value.metric_name
    namespace     = "${local.name}/API"
    value         = each.key == "rate_limit_rejected" || each.key == "rate_limit_unavailable" || each.key == "authentication_rejected" || each.key == "request_failed" ? "1" : "0"
    default_value = 0
  }
}

resource "aws_cloudwatch_metric_alarm" "outbox_pending" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-outbox-pending-high"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 2
  metric_name         = "OutboxPending"
  namespace           = "${local.name}/Outbox"
  period              = 60
  statistic           = "Maximum"
  threshold           = var.outbox_pending_alarm_threshold
  treat_missing_data  = "notBreaching"
  alarm_description   = "Pending outbox commands exceeded the staging backlog threshold for two minutes."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "outbox_oldest_pending_age" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-outbox-oldest-pending-age-high"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 2
  metric_name         = "OutboxOldestPendingAgeSeconds"
  namespace           = "${local.name}/Outbox"
  period              = 60
  statistic           = "Maximum"
  threshold           = var.outbox_oldest_pending_alarm_seconds
  treat_missing_data  = "notBreaching"
  alarm_description   = "The oldest pending outbox command exceeded the staging age threshold for two minutes."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "outbox_dead" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-outbox-dead-letter-present"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "OutboxDead"
  namespace           = "${local.name}/Outbox"
  period              = 60
  statistic           = "Maximum"
  threshold           = 0
  treat_missing_data  = "notBreaching"
  alarm_description   = "One or more outbox commands entered the dead-letter state."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "worker_heartbeat" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-worker-heartbeat-missing"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 2
  metric_name         = "WorkerHeartbeats"
  namespace           = "${local.name}/Worker"
  period              = 60
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "breaching"
  alarm_description   = "No outbox-worker heartbeat was observed across two consecutive one-minute periods."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "worker_cycle_failed" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-worker-cycle-failed"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "WorkerCycleFailures"
  namespace           = "${local.name}/Worker"
  period              = 300
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_description   = "An outbox-worker cycle failed; inspect sanitized worker logs."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "provider_webhook_failure_rate" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-provider-webhook-failure-rate"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = var.provider_webhook_error_rate_percent
  treat_missing_data  = "notBreaching"
  alarm_description   = "Provider webhook failures exceeded the configured percentage after the minimum failure count in five minutes."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags

  metric_query {
    id          = "accepted"
    return_data = false
    metric {
      metric_name = "ProviderWebhookAccepted"
      namespace   = "${local.name}/Provider"
      period      = 300
      stat        = "Sum"
    }
  }

  metric_query {
    id          = "failures"
    return_data = false
    metric {
      metric_name = "ProviderWebhookFailures"
      namespace   = "${local.name}/Provider"
      period      = 300
      stat        = "Sum"
    }
  }

  metric_query {
    id          = "error_rate"
    expression  = "IF(failures >= ${var.provider_webhook_min_failure_count}, 100 * failures / (failures + accepted), 0)"
    label       = "Provider webhook failure rate (%)"
    return_data = true
  }
}

resource "aws_cloudwatch_metric_alarm" "api_rate_limit_unavailable" {
  alarm_name          = "${local.name}-api-rate-limit-unavailable"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "APIRateLimitUnavailable"
  namespace           = "${local.name}/API"
  period              = 300
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_description   = "The API could not make an authoritative tenant rate-limit decision."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "api_request_failures" {
  alarm_name          = "${local.name}-api-request-failures"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "APIRequestFailures"
  namespace           = "${local.name}/API"
  period              = 300
  statistic           = "Sum"
  threshold           = 5
  treat_missing_data  = "notBreaching"
  alarm_description   = "Five or more sanitized API internal-error events occurred in five minutes."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_dashboard" "staging_operations" {
  dashboard_name = "${local.name}-operations"
  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "text"
        x      = 0
        y      = 0
        width  = 24
        height = 2
        properties = {
          markdown = "## Staging operations\nAggregate metrics only. Provider/worker widgets remain empty while live Twilio is disabled. Alarm notifications require a confirmed owner-controlled SNS subscription."
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 2
        width  = 12
        height = 6
        properties = {
          title  = "Outbox queue health"
          region = var.region
          view   = "timeSeries"
          period = 60
          stat   = "Maximum"
          metrics = [
            ["${local.name}/Outbox", "OutboxPending"],
            ["${local.name}/Outbox", "OutboxLeased"],
            ["${local.name}/Outbox", "OutboxDead"],
            ["${local.name}/Outbox", "OutboxExpiredLeases"],
            ["${local.name}/Outbox", "OutboxOldestPendingAgeSeconds"]
          ]
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 2
        width  = 12
        height = 6
        properties = {
          title  = "Worker delivery and liveness"
          region = var.region
          view   = "timeSeries"
          period = 60
          stat   = "Sum"
          metrics = [
            ["${local.name}/Worker", "WorkerCycleClaimed"],
            ["${local.name}/Worker", "WorkerCycleAcknowledged"],
            ["${local.name}/Worker", "WorkerCycleDeferred"],
            ["${local.name}/Worker", "WorkerCycleReconciliationRequired"],
            ["${local.name}/Worker", "WorkerCycleFailures"],
            ["${local.name}/Worker", "WorkerHeartbeats"]
          ]
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 8
        width  = 12
        height = 6
        properties = {
          title  = "Provider callback outcomes"
          region = var.region
          view   = "timeSeries"
          period = 300
          stat   = "Sum"
          metrics = [
            ["${local.name}/Provider", "ProviderWebhookAccepted"],
            ["${local.name}/Provider", "ProviderWebhookSignatureRejected"],
            ["${local.name}/Provider", "ProviderWebhookAccountScopeRejected"],
            ["${local.name}/Provider", "ProviderWebhookRateLimited"],
            ["${local.name}/Provider", "ProviderWebhookFailures"]
          ]
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 8
        width  = 12
        height = 6
        properties = {
          title  = "API admission and failures"
          region = var.region
          view   = "timeSeries"
          period = 300
          stat   = "Sum"
          metrics = [
            ["${local.name}/API", "APIRateLimitRejected"],
            ["${local.name}/API", "APIRateLimitUnavailable"],
            ["${local.name}/API", "APIAuthenticationRejected"],
            ["${local.name}/API", "APIRequestFailures"]
          ]
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 14
        width  = 12
        height = 6
        properties = {
          title  = "Retention outcomes"
          region = var.region
          view   = "timeSeries"
          period = 300
          stat   = "Sum"
          metrics = [
            ["${local.name}/Retention", "RetentionCycleCompleted"],
            ["${local.name}/Retention", "RetentionCycleFailures"],
            ["${local.name}/Retention", "RetentionDeleteRetries"]
          ]
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 14
        width  = 12
        height = 6
        properties = {
          title  = "API service CPU"
          region = var.region
          view   = "timeSeries"
          period = 60
          stat   = "Average"
          metrics = [
            ["AWS/ECS", "CPUUtilization", "ClusterName", aws_ecs_cluster.main.name, "ServiceName", aws_ecs_service.api.name]
          ]
        }
      }
    ]
  })
}

output "operations_dashboard_name" {
  description = "CloudWatch staging operations dashboard name."
  value       = aws_cloudwatch_dashboard.staging_operations.dashboard_name
}
