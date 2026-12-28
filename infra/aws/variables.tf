variable "region" {
  type    = string
  default = "eu-central-1"
}

variable "project" {
  type    = string
  default = "ios-sim-call-recorder"
}

variable "environment" {
  type    = string
  default = "staging"
}

variable "vpc_id" {
  type = string
}

variable "public_subnet_ids" {
  type = list(string)
  validation {
    condition     = length(var.public_subnet_ids) >= 2
    error_message = "Provide public subnets in at least two AZs."
  }
}

variable "private_subnet_ids" {
  type = list(string)
  validation {
    condition     = length(var.private_subnet_ids) >= 2
    error_message = "Provide private subnets in at least two AZs."
  }
}

variable "certificate_arn" {
  type        = string
  description = "ACM certificate ARN for the public API hostname."
}

variable "public_origin" {
  type        = string
  description = "Canonical HTTPS origin, e.g. https://api-staging.example.com"
  validation {
    condition     = startswith(var.public_origin, "https://") && !endswith(var.public_origin, "/")
    error_message = "public_origin must be an HTTPS origin without a trailing slash."
  }
}

variable "application_secret_arn" {
  type        = string
  description = "Secrets Manager JSON secret with BRIDGE_API_TOKEN_HASHES and, when enabled, Twilio and address-vault values."
}

variable "github_oidc_provider_arn" {
  type        = string
  description = "ARN of the GitHub Actions OIDC provider in this AWS account."
}

variable "github_repository" {
  type    = string
  default = "mojtaba-arvin/ios-sim-call-recorder"
}

variable "enable_live_twilio" {
  type        = bool
  default     = false
  description = "Keep false until legal review and live carrier/device validation pass."
}

variable "db_username" {
  type    = string
  default = "bridge_app"
}

variable "api_cpu" {
  type    = number
  default = 256
}

variable "api_memory" {
  type    = number
  default = 512
}

variable "worker_desired_count" {
  type    = number
  default = 1
}

variable "retention_desired_count" {
  type    = number
  default = 1
}

variable "tags" {
  type    = map(string)
  default = {}
}

variable "waf_rate_limit_per_ip" {
  type        = number
  default     = 2000
  description = "Maximum requests per source IP in a rolling five-minute WAF window before blocking."
  validation {
    condition     = var.waf_rate_limit_per_ip >= 100 && var.waf_rate_limit_per_ip <= 20000 && var.waf_rate_limit_per_ip == floor(var.waf_rate_limit_per_ip)
    error_message = "waf_rate_limit_per_ip must be between 100 and 20000."
  }
}

variable "alarm_sns_topic_arn" {
  type        = string
  default     = null
  nullable    = true
  description = "Optional pre-created SNS topic ARN for operational CloudWatch alarm and recovery notifications."
  validation {
    condition     = var.alarm_sns_topic_arn == null || startswith(var.alarm_sns_topic_arn, "arn:")
    error_message = "alarm_sns_topic_arn must be null or an SNS topic ARN."
  }
}

variable "staging_monthly_budget_usd" {
  type        = number
  description = "Owner-approved monthly AWS staging budget ceiling in USD. Required; this is an alert threshold, not a hard spend cap."
  validation {
    condition     = var.staging_monthly_budget_usd > 0
    error_message = "staging_monthly_budget_usd must be greater than zero and explicitly approved by the account owner."
  }
}

variable "staging_test_window_daily_budget_usd" {
  type        = number
  description = "Owner-approved daily USD cost-alert ceiling for a short staging test window. This is an alert, not a hard cap."
  validation {
    condition     = var.staging_test_window_daily_budget_usd > 0
    error_message = "staging_test_window_daily_budget_usd must be greater than zero and explicitly approved by the account owner."
  }
}

variable "budget_alert_emails" {
  type        = list(string)
  description = "Owner-controlled email addresses for AWS staging budget notifications. SNS subscriptions require recipient confirmation."
  validation {
    condition     = length(var.budget_alert_emails) > 0 && length(distinct(var.budget_alert_emails)) == length(var.budget_alert_emails) && alltrue([for address in var.budget_alert_emails : can(regex("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$", address))])
    error_message = "Provide at least one valid owner-controlled budget alert email address."
  }
}

variable "cost_anomaly_threshold_usd" {
  type        = number
  description = "Owner-approved absolute USD impact threshold for daily AWS Cost Anomaly Detection notifications."
  validation {
    condition     = var.cost_anomaly_threshold_usd > 0
    error_message = "cost_anomaly_threshold_usd must be greater than zero and explicitly approved by the account owner."
  }
}


variable "outbox_pending_alarm_threshold" {
  type        = number
  default     = 25
  description = "Staging alert threshold for the aggregate pending outbox count."
  validation {
    condition     = var.outbox_pending_alarm_threshold >= 1 && var.outbox_pending_alarm_threshold == floor(var.outbox_pending_alarm_threshold)
    error_message = "outbox_pending_alarm_threshold must be a positive integer."
  }
}

variable "outbox_oldest_pending_alarm_seconds" {
  type        = number
  default     = 300
  description = "Staging alert threshold for the age of the oldest pending outbox command."
  validation {
    condition     = var.outbox_oldest_pending_alarm_seconds >= 30 && var.outbox_oldest_pending_alarm_seconds == floor(var.outbox_oldest_pending_alarm_seconds)
    error_message = "outbox_oldest_pending_alarm_seconds must be an integer of at least 30 seconds."
  }
}

variable "provider_webhook_error_rate_percent" {
  type        = number
  default     = 10
  description = "Staging provider-webhook failure-rate alert threshold, evaluated only after the minimum failure count."
  validation {
    condition     = var.provider_webhook_error_rate_percent > 0 && var.provider_webhook_error_rate_percent <= 100
    error_message = "provider_webhook_error_rate_percent must be greater than zero and at most 100."
  }
}

variable "provider_webhook_min_failure_count" {
  type        = number
  default     = 5
  description = "Minimum provider webhook failures in five minutes before the failure-rate alarm evaluates."
  validation {
    condition     = var.provider_webhook_min_failure_count >= 1 && var.provider_webhook_min_failure_count == floor(var.provider_webhook_min_failure_count)
    error_message = "provider_webhook_min_failure_count must be a positive integer."
  }
}
