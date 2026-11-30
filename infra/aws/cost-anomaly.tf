# Cost Explorer uses the us-east-1 endpoint for Cost Anomaly Detection.
provider "aws" {
  alias  = "cost_management"
  region = "us-east-1"
}

resource "aws_ce_anomaly_monitor" "staging" {
  provider          = aws.cost_management
  name              = "${local.name}-service-anomaly"
  monitor_type      = "DIMENSIONAL"
  monitor_dimension = "SERVICE"
  tags              = local.common_tags
}

resource "aws_ce_anomaly_subscription" "staging" {
  provider         = aws.cost_management
  name             = "${local.name}-daily-anomaly-alerts"
  frequency        = "DAILY"
  monitor_arn_list = [aws_ce_anomaly_monitor.staging.arn]

  dynamic "subscriber" {
    for_each = toset(var.budget_alert_emails)
    content {
      type    = "EMAIL"
      address = subscriber.value
    }
  }

  threshold_expression {
    dimension {
      key           = "ANOMALY_TOTAL_IMPACT_ABSOLUTE"
      match_options = ["GREATER_THAN_OR_EQUAL"]
      values        = [tostring(var.cost_anomaly_threshold_usd)]
    }
  }

  tags = local.common_tags
}
