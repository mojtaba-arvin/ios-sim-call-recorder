terraform {
  required_version = ">= 1.6.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.region
}

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  name = "${var.project}-${var.environment}"
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "Terraform"
  })
  db_name = "bridge"
  api_provider_secret_keys = [
    "TWILIO_ACCOUNT_SID",
    "TWILIO_AUTH_TOKENS_JSON",
    "TWILIO_API_KEY",
    "TWILIO_API_SECRET",
    "TWILIO_PROVIDER_ACCOUNT_ID",
    "TWILIO_FROM_NUMBER",
    "TWILIO_CONSENT_POLICY_VERSION",
    "TWILIO_CONSENT_DISCLOSURE",
    "PARTICIPANT_ADDRESS_KEY_HEX"
  ]
  worker_provider_secret_keys = [
    "TWILIO_ACCOUNT_SID",
    "TWILIO_API_KEY",
    "TWILIO_API_SECRET",
    "TWILIO_PROVIDER_ACCOUNT_ID",
    "TWILIO_FROM_NUMBER",
    "TWILIO_CONSENT_DISCLOSURE",
    "PARTICIPANT_ADDRESS_KEY_HEX"
  ]
  retention_provider_secret_keys = [
    "TWILIO_ACCOUNT_SID",
    "TWILIO_API_KEY",
    "TWILIO_API_SECRET",
    "TWILIO_PROVIDER_ACCOUNT_ID"
  ]
  api_secrets = concat(
    [
      {
        name      = "DATABASE_HOST"
        valueFrom = "${aws_db_instance.database.master_user_secret[0].secret_arn}:host::"
      },
      {
        name      = "DATABASE_USER"
        valueFrom = "${aws_db_instance.database.master_user_secret[0].secret_arn}:username::"
      },
      {
        name      = "DATABASE_PASSWORD"
        valueFrom = "${aws_db_instance.database.master_user_secret[0].secret_arn}:password::"
      },
      {
        name      = "BRIDGE_API_TOKEN_HASHES"
        valueFrom = "${var.application_secret_arn}:BRIDGE_API_TOKEN_HASHES::"
      }
    ],
    var.enable_live_twilio ? [
      for key in local.api_provider_secret_keys : {
        name      = key
        valueFrom = "${var.application_secret_arn}:${key}::"
      }
    ] : []
  )
  worker_secrets = concat(
    [
      {
        name      = "DATABASE_HOST"
        valueFrom = "${aws_db_instance.database.master_user_secret[0].secret_arn}:host::"
      },
      {
        name      = "DATABASE_USER"
        valueFrom = "${aws_db_instance.database.master_user_secret[0].secret_arn}:username::"
      },
      {
        name      = "DATABASE_PASSWORD"
        valueFrom = "${aws_db_instance.database.master_user_secret[0].secret_arn}:password::"
      }
    ],
    [
      for key in local.worker_provider_secret_keys : {
        name      = key
        valueFrom = "${var.application_secret_arn}:${key}::"
      }
    ]
  )
  retention_secrets = concat(
    [
      {
        name      = "DATABASE_HOST"
        valueFrom = "${aws_db_instance.database.master_user_secret[0].secret_arn}:host::"
      },
      {
        name      = "DATABASE_USER"
        valueFrom = "${aws_db_instance.database.master_user_secret[0].secret_arn}:username::"
      },
      {
        name      = "DATABASE_PASSWORD"
        valueFrom = "${aws_db_instance.database.master_user_secret[0].secret_arn}:password::"
      }
    ],
    [
      for key in local.retention_provider_secret_keys : {
        name      = key
        valueFrom = "${var.application_secret_arn}:${key}::"
      }
    ]
  )
}

# Account-level monthly staging spend guardrail. AWS Budgets sends alerts; it
# does not stop or cap resource consumption.
resource "aws_sns_topic" "staging_budget_alerts" {
  provider = aws.cost_management
  name     = "${local.name}-budget-alerts"
  tags     = local.common_tags
}

resource "aws_sns_topic_subscription" "staging_budget_alerts" {
  provider = aws.cost_management
  for_each = toset(var.budget_alert_emails)

  topic_arn = aws_sns_topic.staging_budget_alerts.arn
  protocol  = "email"
  endpoint  = each.value
}

resource "aws_sns_topic_policy" "staging_budget_alerts" {
  provider = aws.cost_management
  arn      = aws_sns_topic.staging_budget_alerts.arn
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowAWSBudgetsToPublish"
      Effect    = "Allow"
      Principal = { Service = "budgets.amazonaws.com" }
      Action    = "sns:Publish"
      Resource  = aws_sns_topic.staging_budget_alerts.arn
      Condition = {
        StringEquals = {
          "aws:SourceAccount" = data.aws_caller_identity.current.account_id
        }
      }
    }]
  })
}

resource "aws_budgets_budget" "staging_monthly" {
  provider     = aws.cost_management
  name         = "${local.name}-monthly-cost"
  budget_type  = "COST"
  limit_amount = tostring(var.staging_monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator       = "GREATER_THAN"
    threshold                 = 50
    threshold_type            = "PERCENTAGE"
    notification_type         = "ACTUAL"
    subscriber_sns_topic_arns = [aws_sns_topic.staging_budget_alerts.arn]
  }

  notification {
    comparison_operator       = "GREATER_THAN"
    threshold                 = 80
    threshold_type            = "PERCENTAGE"
    notification_type         = "ACTUAL"
    subscriber_sns_topic_arns = [aws_sns_topic.staging_budget_alerts.arn]
  }

  notification {
    comparison_operator       = "GREATER_THAN"
    threshold                 = 100
    threshold_type            = "PERCENTAGE"
    notification_type         = "ACTUAL"
    subscriber_sns_topic_arns = [aws_sns_topic.staging_budget_alerts.arn]
  }

  notification {
    comparison_operator       = "GREATER_THAN"
    threshold                 = 100
    threshold_type            = "PERCENTAGE"
    notification_type         = "FORECASTED"
    subscriber_sns_topic_arns = [aws_sns_topic.staging_budget_alerts.arn]
  }

  depends_on = [aws_sns_topic_policy.staging_budget_alerts]
}


# Short test-window guardrail. This daily alert budget is not a hard spend cap;
# keep live resources only for an explicitly approved, bounded test window.
resource "aws_budgets_budget" "staging_test_window_daily" {
  provider     = aws.cost_management
  name         = "${local.name}-test-window-daily-cost"
  budget_type  = "COST"
  limit_amount = tostring(var.staging_test_window_daily_budget_usd)
  limit_unit   = "USD"
  time_unit    = "DAILY"

  notification {
    comparison_operator       = "GREATER_THAN"
    threshold                 = 50
    threshold_type            = "PERCENTAGE"
    notification_type         = "ACTUAL"
    subscriber_sns_topic_arns = [aws_sns_topic.staging_budget_alerts.arn]
  }

  notification {
    comparison_operator       = "GREATER_THAN"
    threshold                 = 80
    threshold_type            = "PERCENTAGE"
    notification_type         = "ACTUAL"
    subscriber_sns_topic_arns = [aws_sns_topic.staging_budget_alerts.arn]
  }

  notification {
    comparison_operator       = "GREATER_THAN"
    threshold                 = 100
    threshold_type            = "PERCENTAGE"
    notification_type         = "ACTUAL"
    subscriber_sns_topic_arns = [aws_sns_topic.staging_budget_alerts.arn]
  }

  notification {
    comparison_operator       = "GREATER_THAN"
    threshold                 = 100
    threshold_type            = "PERCENTAGE"
    notification_type         = "FORECASTED"
    subscriber_sns_topic_arns = [aws_sns_topic.staging_budget_alerts.arn]
  }

  depends_on = [aws_sns_topic_policy.staging_budget_alerts]
}


resource "aws_kms_key" "media" {
  description             = "${local.name} media encryption"
  deletion_window_in_days = 30
  enable_key_rotation     = true
  tags                    = local.common_tags
}

resource "aws_kms_alias" "media" {
  name          = "alias/${local.name}-media"
  target_key_id = aws_kms_key.media.key_id
}

resource "aws_s3_bucket" "media" {
  bucket        = "${local.name}-media-${data.aws_caller_identity.current.account_id}"
  force_destroy = false
  tags          = local.common_tags
}

resource "aws_s3_bucket_public_access_block" "media" {
  bucket                  = aws_s3_bucket.media.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "media" {
  bucket = aws_s3_bucket.media.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.media.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "media" {
  bucket = aws_s3_bucket.media.id
  rule {
    id     = "expire-noncurrent-versions"
    status = "Enabled"
    filter {}
    expiration {
      days = 90
    }
  }
}

resource "aws_db_subnet_group" "database" {
  name       = "${local.name}-db"
  subnet_ids = var.private_subnet_ids
  tags       = local.common_tags
}

resource "aws_security_group" "load_balancer" {
  name   = "${local.name}-alb"
  vpc_id = var.vpc_id

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = local.common_tags
}

resource "aws_security_group" "application" {
  name   = "${local.name}-application"
  vpc_id = var.vpc_id

  ingress {
    from_port       = 8000
    to_port         = 8000
    protocol        = "tcp"
    security_groups = [aws_security_group.load_balancer.id]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = local.common_tags
}

resource "aws_security_group" "database" {
  name   = "${local.name}-database"
  vpc_id = var.vpc_id

  ingress {
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.application.id]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = local.common_tags
}

resource "aws_db_instance" "database" {
  identifier                    = "${local.name}-postgres"
  engine                        = "postgres"
  instance_class                = "db.t4g.micro"
  allocated_storage             = 20
  max_allocated_storage         = 50
  db_name                       = local.db_name
  username                      = var.db_username
  manage_master_user_password   = true
  master_user_secret_kms_key_id = aws_kms_key.media.arn
  port                          = 5432
  db_subnet_group_name          = aws_db_subnet_group.database.name
  vpc_security_group_ids        = [aws_security_group.database.id]
  publicly_accessible           = false
  storage_encrypted             = true
  kms_key_id                    = aws_kms_key.media.arn
  backup_retention_period       = 1
  deletion_protection           = false
  skip_final_snapshot           = true
  auto_minor_version_upgrade    = true
  tags                          = local.common_tags
}

resource "aws_ecr_repository" "backend" {
  name                 = "${local.name}-backend"
  image_tag_mutability = "MUTABLE"
  image_scanning_configuration {
    scan_on_push = true
  }
  encryption_configuration {
    encryption_type = "KMS"
    kms_key         = aws_kms_key.media.arn
  }
  tags = local.common_tags
}

resource "aws_cloudwatch_log_group" "api" {
  name              = "/ecs/${local.name}/api"
  retention_in_days = 30
  tags              = local.common_tags
}

resource "aws_cloudwatch_log_group" "worker" {
  name              = "/ecs/${local.name}/worker"
  retention_in_days = 30
  tags              = local.common_tags
}

resource "aws_cloudwatch_log_group" "retention" {
  name              = "/ecs/${local.name}/retention"
  retention_in_days = 30
  tags              = local.common_tags
}

resource "aws_lb" "api" {
  name               = substr("${local.name}-api", 0, 32)
  load_balancer_type = "application"
  subnets            = var.public_subnet_ids
  security_groups    = [aws_security_group.load_balancer.id]
  internal           = false
  tags               = local.common_tags
}

resource "aws_lb_target_group" "api" {
  name        = substr("${local.name}-api", 0, 32)
  port        = 8000
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "ip"

  health_check {
    path                = "/health/ready"
    matcher             = "200"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
  tags = local.common_tags
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.api.arn
  port              = 443
  protocol          = "HTTPS"
  certificate_arn   = var.certificate_arn
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api.arn
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.api.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

resource "aws_ecs_cluster" "main" {
  name = local.name
  setting {
    name  = "containerInsights"
    value = "enabled"
  }
  tags = local.common_tags
}

resource "aws_iam_role" "task_execution" {
  name = "${local.name}-task-execution"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "task_execution" {
  role       = aws_iam_role.task_execution.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "task_secrets" {
  role = aws_iam_role.task_execution.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = [aws_db_instance.database.master_user_secret[0].secret_arn, var.application_secret_arn]
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = [aws_kms_key.media.arn]
      }
    ]
  })
}

resource "aws_iam_role" "task" {
  name = "${local.name}-task"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
  tags = local.common_tags
}

resource "aws_iam_role_policy" "task_media" {
  role = aws_iam_role.task.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:GetObject", "s3:DeleteObject"]
        Resource = ["${aws_s3_bucket.media.arn}/tenants/*"]
      },
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = [aws_s3_bucket.media.arn]
        Condition = {
          StringLike = { "s3:prefix" = ["tenants/*"] }
        }
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Encrypt", "kms:Decrypt", "kms:GenerateDataKey", "kms:DescribeKey"]
        Resource = [aws_kms_key.media.arn]
      }
    ]
  })
}

locals {
  api_container = {
    name      = "api"
    image     = "${aws_ecr_repository.backend.repository_url}:staging"
    essential = true
    command   = ["sh", "-c", "python migrate.py && uvicorn asgi:create_app --factory --host 0.0.0.0 --port 8000"]
    portMappings = [{
      containerPort = 8000
      hostPort      = 8000
      protocol      = "tcp"
    }]
    environment = [
      { name = "TWILIO_ENABLED", value = tostring(var.enable_live_twilio) },
      { name = "MEDIA_BUCKET", value = aws_s3_bucket.media.bucket },
      { name = "MEDIA_KMS_KEY_ID", value = aws_kms_key.media.arn },
      { name = "TWILIO_PUBLIC_ORIGIN", value = var.public_origin },
      { name = "MEDIA_RETENTION_DAYS", value = "30" },
      { name = "DATABASE_PORT", value = "5432" },
      { name = "DATABASE_NAME", value = local.db_name }
    ]
    secrets = local.api_secrets
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.api.name
        awslogs-region        = var.region
        awslogs-stream-prefix = "api"
      }
    }
  }
  worker_container = {
    name      = "worker"
    image     = "${aws_ecr_repository.backend.repository_url}:staging"
    essential = true
    command   = ["python", "worker_main.py"]
    environment = [
      { name = "TWILIO_PUBLIC_ORIGIN", value = var.public_origin },
      { name = "DATABASE_PORT", value = "5432" },
      { name = "DATABASE_NAME", value = local.db_name }
    ]
    secrets = local.worker_secrets
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.worker.name
        awslogs-region        = var.region
        awslogs-stream-prefix = "worker"
      }
    }
  }
  retention_container = {
    name      = "retention"
    image     = "${aws_ecr_repository.backend.repository_url}:staging"
    essential = true
    command   = ["python", "retention_main.py"]
    environment = [
      { name = "MEDIA_BUCKET", value = aws_s3_bucket.media.bucket },
      { name = "MEDIA_KMS_KEY_ID", value = aws_kms_key.media.arn },
      { name = "DATABASE_PORT", value = "5432" },
      { name = "DATABASE_NAME", value = local.db_name }
    ]
    secrets = local.retention_secrets
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.retention.name
        awslogs-region        = var.region
        awslogs-stream-prefix = "retention"
      }
    }
  }
}

resource "aws_ecs_task_definition" "api" {
  family                   = "${local.name}-api"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = tostring(var.api_cpu)
  memory                   = tostring(var.api_memory)
  execution_role_arn       = aws_iam_role.task_execution.arn
  task_role_arn            = aws_iam_role.task.arn
  container_definitions    = jsonencode([local.api_container])
  tags                     = local.common_tags
}

resource "aws_ecs_task_definition" "worker" {
  family                   = "${local.name}-worker"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.task_execution.arn
  task_role_arn            = aws_iam_role.task.arn
  container_definitions    = jsonencode([local.worker_container])
  tags                     = local.common_tags
}

resource "aws_ecs_task_definition" "retention" {
  family                   = "${local.name}-retention"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.task_execution.arn
  task_role_arn            = aws_iam_role.task.arn
  container_definitions    = jsonencode([local.retention_container])
  tags                     = local.common_tags
}

resource "aws_ecs_service" "api" {
  name                   = "${local.name}-api"
  cluster                = aws_ecs_cluster.main.id
  task_definition        = aws_ecs_task_definition.api.arn
  desired_count          = 1
  launch_type            = "FARGATE"
  enable_execute_command = false

  # ECS task-definition revisions are promoted by the digest-pinned deploy
  # workflow. Terraform owns the service configuration, not the active revision.
  lifecycle {
    ignore_changes = [task_definition]
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
  network_configuration {
    subnets          = var.public_subnet_ids
    security_groups  = [aws_security_group.application.id]
    assign_public_ip = true
  }
  load_balancer {
    target_group_arn = aws_lb_target_group.api.arn
    container_name   = "api"
    container_port   = 8000
  }
  depends_on = [aws_lb_listener.https]
  tags       = local.common_tags
}

resource "aws_ecs_service" "worker" {
  name            = "${local.name}-worker"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.worker.arn
  desired_count   = var.enable_live_twilio ? var.worker_desired_count : 0
  launch_type     = "FARGATE"

  lifecycle {
    ignore_changes = [task_definition]
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
  network_configuration {
    subnets          = var.public_subnet_ids
    security_groups  = [aws_security_group.application.id]
    assign_public_ip = true
  }
  tags = local.common_tags
}

resource "aws_ecs_service" "retention" {
  name            = "${local.name}-retention"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.retention.arn
  desired_count   = var.enable_live_twilio ? var.retention_desired_count : 0
  launch_type     = "FARGATE"

  lifecycle {
    ignore_changes = [task_definition]
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
  network_configuration {
    subnets          = var.public_subnet_ids
    security_groups  = [aws_security_group.application.id]
    assign_public_ip = true
  }
  tags = local.common_tags
}

# Retention worker metrics are created only when the live provider/worker path is enabled.
# The optional SNS topic is supplied by the environment owner; no notification
# endpoint or subscription is invented or provisioned here.
resource "aws_cloudwatch_log_metric_filter" "retention_cycle_completed" {
  count          = var.enable_live_twilio ? 1 : 0
  name           = "${local.name}-retention-cycle-completed"
  log_group_name = aws_cloudwatch_log_group.retention.name
  pattern        = "retention_cycle_completed"

  metric_transformation {
    name          = "RetentionCycleCompleted"
    namespace     = "${local.name}/Retention"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "retention_cycle_failed" {
  count          = var.enable_live_twilio ? 1 : 0
  name           = "${local.name}-retention-cycle-failed"
  log_group_name = aws_cloudwatch_log_group.retention.name
  pattern        = "retention_cycle_failed"

  metric_transformation {
    name          = "RetentionCycleFailures"
    namespace     = "${local.name}/Retention"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "retention_delete_retry_scheduled" {
  count          = var.enable_live_twilio ? 1 : 0
  name           = "${local.name}-retention-delete-retry"
  log_group_name = aws_cloudwatch_log_group.retention.name
  pattern        = "retention_delete_retry_scheduled"

  metric_transformation {
    name          = "RetentionDeleteRetries"
    namespace     = "${local.name}/Retention"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_metric_alarm" "retention_cycle_failed" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-retention-cycle-failed"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "RetentionCycleFailures"
  namespace           = "${local.name}/Retention"
  period              = 60
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_description   = "A retention worker cycle failed; inspect sanitized retention_cycle_failed logs."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "retention_delete_retries" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-retention-delete-retries-high"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "RetentionDeleteRetries"
  namespace           = "${local.name}/Retention"
  period              = 900
  statistic           = "Sum"
  threshold           = 3
  treat_missing_data  = "notBreaching"
  alarm_description   = "Three or more retention deletion retries were scheduled in 15 minutes."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "retention_worker_heartbeat" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-retention-worker-no-heartbeat"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 2
  metric_name         = "RetentionCycleCompleted"
  namespace           = "${local.name}/Retention"
  period              = 180
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "breaching"
  alarm_description   = "No successful retention cycle was observed for two consecutive three-minute periods."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "api_cpu" {
  alarm_name          = "${local.name}-api-cpu-high"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "CPUUtilization"
  namespace           = "AWS/ECS"
  period              = 60
  statistic           = "Average"
  threshold           = 80
  dimensions = {
    ClusterName = aws_ecs_cluster.main.name
    ServiceName = aws_ecs_service.api.name
  }
  alarm_description = "API service CPU above 80% for three periods."
  tags              = local.common_tags
}

data "aws_iam_policy_document" "github_deploy_assume" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [var.github_oidc_provider_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_repository}:ref:refs/heads/main"]
    }
  }
}

resource "aws_iam_role" "github_deploy" {
  name               = "${local.name}-github-deploy"
  assume_role_policy = data.aws_iam_policy_document.github_deploy_assume.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "github_deploy" {
  role = aws_iam_role.github_deploy.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken",
          "ecr:DescribeImages",
          "ecr:BatchCheckLayerAvailability",
          "ecr:CompleteLayerUpload",
          "ecr:InitiateLayerUpload",
          "ecr:PutImage",
          "ecr:UploadLayerPart",
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer"
        ]
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = ["ecs:DescribeServices", "ecs:DescribeTaskDefinition", "ecs:DescribeTasks", "ecs:RunTask", "ecs:UpdateService", "ecs:RegisterTaskDefinition"]
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = ["iam:PassRole"]
        Resource = [aws_iam_role.task_execution.arn, aws_iam_role.task.arn]
      }
    ]
  })
}

output "api_url" {
  value = var.public_origin
}
output "alb_dns_name" {
  value = aws_lb.api.dns_name
}
output "ecr_repository_url" {
  value = aws_ecr_repository.backend.repository_url
}
output "ecs_cluster_name" {
  value = aws_ecs_cluster.main.name
}
output "api_service_name" {
  value = aws_ecs_service.api.name
}
output "api_task_family" {
  value = aws_ecs_task_definition.api.family
}
output "worker_service_name" {
  value = aws_ecs_service.worker.name
}
output "retention_service_name" {
  value = aws_ecs_service.retention.name
}
output "github_deploy_role_arn" {
  value = aws_iam_role.github_deploy.arn
}
output "database_secret_arn" {
  value = aws_db_instance.database.master_user_secret[0].secret_arn
}
output "media_bucket" {
  value = aws_s3_bucket.media.bucket
}
output "media_kms_key_arn" {
  value = aws_kms_key.media.arn
}

# Regional edge protection for the public API. This is an origin-side
# defense-in-depth layer; application authentication and provider signature
# verification remain authoritative.
resource "aws_wafv2_web_acl" "api" {
  name        = "${local.name}-api"
  description = "Managed request protections and per-IP rate limiting for the API ALB."
  scope       = "REGIONAL"

  default_action {
    allow {}
  }

  rule {
    name     = "rate-limit-by-source-ip"
    priority = 0

    action {
      block {}
    }

    statement {
      rate_based_statement {
        limit                 = var.waf_rate_limit_per_ip
        aggregate_key_type    = "IP"
        evaluation_window_sec = 300
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.name}-rate-limit"
      sampled_requests_enabled   = false
    }
  }

  rule {
    name     = "aws-managed-common-rule-set"
    priority = 1

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesCommonRuleSet"
        vendor_name = "AWS"

        # ALB body inspection limits are below the application's 16 KiB
        # request cap. Count this managed rule rather than blocking otherwise
        # valid requests in the 8–16 KiB range.
        rule_action_override {
          name = "SizeRestrictions_BODY"
          action_to_use {
            count {}
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.name}-common-rules"
      sampled_requests_enabled   = false
    }
  }

  rule {
    name     = "aws-managed-known-bad-inputs"
    priority = 2

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.name}-known-bad-inputs"
      sampled_requests_enabled   = false
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "${local.name}-api-web-acl"
    sampled_requests_enabled   = false
  }

  tags = local.common_tags
}

resource "aws_wafv2_web_acl_association" "api" {
  resource_arn = aws_lb.api.arn
  web_acl_arn  = aws_wafv2_web_acl.api.arn
}

output "api_web_acl_arn" {
  value = aws_wafv2_web_acl.api.arn
}



# Application-level outbox and worker telemetry. Metric filters consume only
# aggregate JSON fields; no tenant, session, command, phone or provider IDs are
# used as dimensions.
resource "aws_cloudwatch_log_metric_filter" "outbox_health" {
  name           = "${local.name}-outbox-health"
  log_group_name = aws_cloudwatch_log_group.worker.name
  pattern        = "{ $.event = \"outbox_health\" }"

  metric_transformation {
    name          = "PendingCommands"
    namespace     = "${local.name}/Outbox"
    value         = "$.pending"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "outbox_leased" {
  name           = "${local.name}-outbox-leased"
  log_group_name = aws_cloudwatch_log_group.worker.name
  pattern        = "{ $.event = \"outbox_health\" }"

  metric_transformation {
    name          = "LeasedCommands"
    namespace     = "${local.name}/Outbox"
    value         = "$.leased"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "outbox_dead" {
  name           = "${local.name}-outbox-dead"
  log_group_name = aws_cloudwatch_log_group.worker.name
  pattern        = "{ $.event = \"outbox_health\" }"

  metric_transformation {
    name          = "DeadLetterCommands"
    namespace     = "${local.name}/Outbox"
    value         = "$.dead"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "outbox_oldest_age" {
  name           = "${local.name}-outbox-oldest-age"
  log_group_name = aws_cloudwatch_log_group.worker.name
  pattern        = "{ $.event = \"outbox_health\" }"

  metric_transformation {
    name          = "OldestPendingAgeSeconds"
    namespace     = "${local.name}/Outbox"
    value         = "$.oldest_pending_age_seconds"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "outbox_expired_leases" {
  name           = "${local.name}-outbox-expired-leases"
  log_group_name = aws_cloudwatch_log_group.worker.name
  pattern        = "{ $.event = \"outbox_health\" }"

  metric_transformation {
    name          = "ExpiredLeases"
    namespace     = "${local.name}/Outbox"
    value         = "$.expired_leases"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "worker_deferred" {
  name           = "${local.name}-worker-deferred"
  log_group_name = aws_cloudwatch_log_group.worker.name
  pattern        = "{ $.event = \"worker_cycle\" }"

  metric_transformation {
    name          = "DeferredCommands"
    namespace     = "${local.name}/Outbox"
    value         = "$.deferred"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "worker_heartbeat" {
  name           = "${local.name}-worker-heartbeat"
  log_group_name = aws_cloudwatch_log_group.worker.name
  pattern        = "{ $.event = \"worker_heartbeat\" }"

  metric_transformation {
    name          = "WorkerHeartbeat"
    namespace     = "${local.name}/Outbox"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "worker_cycle_failed" {
  name           = "${local.name}-worker-cycle-failed"
  log_group_name = aws_cloudwatch_log_group.worker.name
  pattern        = "{ $.event = \"worker_cycle_failed\" }"

  metric_transformation {
    name          = "WorkerCycleFailures"
    namespace     = "${local.name}/Outbox"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "worker_reconciliation_required" {
  name           = "${local.name}-worker-reconciliation-required"
  log_group_name = aws_cloudwatch_log_group.worker.name
  pattern        = "{ $.event = \"worker_cycle\" }"

  metric_transformation {
    name          = "ReconciliationRequired"
    namespace     = "${local.name}/Outbox"
    value         = "$.reconciliation_required"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "worker_cycle_duration" {
  name           = "${local.name}-worker-cycle-duration"
  log_group_name = aws_cloudwatch_log_group.worker.name
  pattern        = "{ $.event = \"worker_cycle\" }"

  metric_transformation {
    name          = "WorkerCycleDurationMs"
    namespace     = "${local.name}/Outbox"
    value         = "$.duration_ms"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "provider_command_failures" {
  name           = "${local.name}-provider-command-failures"
  log_group_name = aws_cloudwatch_log_group.worker.name
  pattern        = "{ $.event = \"worker_error_category\" }"

  metric_transformation {
    name      = "ProviderCommandFailures"
    namespace = "${local.name}/Outbox"
    value     = "$.count"
    dimensions = {
      ErrorCode = "$.error_code"
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "outbox_dead_letters" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-outbox-dead-letters"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "DeadLetterCommands"
  namespace           = "${local.name}/Outbox"
  period              = 60
  statistic           = "Maximum"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_description   = "One or more outbox commands reached the dead-letter state."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "outbox_oldest_pending" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-outbox-oldest-pending"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 2
  metric_name         = "OldestPendingAgeSeconds"
  namespace           = "${local.name}/Outbox"
  period              = 60
  statistic           = "Maximum"
  threshold           = 300
  treat_missing_data  = "notBreaching"
  alarm_description   = "The oldest unfinished outbox command is at least five minutes old."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "outbox_expired_leases" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-outbox-expired-leases"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "ExpiredLeases"
  namespace           = "${local.name}/Outbox"
  period              = 300
  statistic           = "Maximum"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_description   = "At least one leased outbox command has passed its lease expiry; inspect worker saturation and provider reconciliation."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "outbox_deferred" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-outbox-deferred-commands"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "DeferredCommands"
  namespace           = "${local.name}/Outbox"
  period              = 300
  statistic           = "Sum"
  threshold           = 10
  treat_missing_data  = "notBreaching"
  alarm_description   = "Ten or more outbox commands were deferred in five minutes; inspect sanitized provider/dispatcher error categories."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "worker_heartbeat_missing" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-worker-heartbeat-missing"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 2
  metric_name         = "WorkerHeartbeat"
  namespace           = "${local.name}/Outbox"
  period              = 60
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "breaching"
  alarm_description   = "No worker heartbeat was observed across two one-minute periods."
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
  namespace           = "${local.name}/Outbox"
  period              = 60
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_description   = "A supervised worker cycle raised an unexpected exception."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "worker_reconciliation_required" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-worker-reconciliation-required"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "ReconciliationRequired"
  namespace           = "${local.name}/Outbox"
  period              = 300
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_description   = "At least one provider command has an unknown remote outcome and requires reconciliation."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

# API admission events are emitted as standalone, identifier-free JSON.
resource "aws_cloudwatch_log_metric_filter" "api_rate_limit_allowed" {
  name           = "${local.name}-api-rate-limit-allowed"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = "{ $.event = \"api_rate_limit_allowed\" }"

  metric_transformation {
    name          = "APIRateLimitAllowed"
    namespace     = "${local.name}/API"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "api_rate_limit_rejected" {
  name           = "${local.name}-api-rate-limit-rejected"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = "{ $.event = \"api_rate_limit_rejected\" }"

  metric_transformation {
    name          = "APIRateLimitRejected"
    namespace     = "${local.name}/API"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "api_rate_limit_unavailable" {
  name           = "${local.name}-api-rate-limit-unavailable"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = "{ $.event = \"api_rate_limit_unavailable\" }"

  metric_transformation {
    name          = "APIRateLimitUnavailable"
    namespace     = "${local.name}/API"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "api_authentication_rejected" {
  name           = "${local.name}-api-authentication-rejected"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = "{ $.event = \"api_authentication_rejected\" }"

  metric_transformation {
    name          = "APIAuthenticationRejected"
    namespace     = "${local.name}/API"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "api_request_failed" {
  name           = "${local.name}-api-request-failed"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = "{ $.event = \"api_request_failed\" }"

  metric_transformation {
    name          = "APIRequestFailures"
    namespace     = "${local.name}/API"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_dashboard" "operations" {
  dashboard_name = "${local.name}-operations"
  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 12
        height = 6
        properties = {
          title  = "Outbox queue health"
          region = var.region
          period = 60
          metrics = [
            ["${local.name}/Outbox", "PendingCommands", { stat = "Maximum" }],
            [".", "LeasedCommands", { stat = "Maximum" }],
            [".", "DeadLetterCommands", { stat = "Maximum" }],
            [".", "ExpiredLeases", { stat = "Maximum" }],
          ]
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 0
        width  = 12
        height = 6
        properties = {
          title  = "Worker and provider dispatch health"
          region = var.region
          period = 60
          metrics = [
            ["${local.name}/Outbox", "DeferredCommands", { stat = "Sum" }],
            [".", "ReconciliationRequired", { stat = "Sum" }],
            [".", "WorkerCycleFailures", { stat = "Sum" }],
            [".", "WorkerHeartbeat", { stat = "Sum" }],
            [".", "WorkerCycleDurationMs", { stat = "Maximum" }],
            {
              expression = "SEARCH('{${local.name}/Outbox,ErrorCode} MetricName=\"ProviderCommandFailures\"', 'Sum', 300)"
              id         = "e1"
              label      = "Provider command failures by category"
            },
            ["${local.name}/ProviderWebhook", "WebhookAccepted", { stat = "Sum" }],
            [".", "WebhookSignatureRejected", { stat = "Sum" }],
            [".", "WebhookRateLimited", { stat = "Sum" }],
            [".", "WebhookAccountScopeRejected", { stat = "Sum" }],
            [".", "WebhookAdmissionUnavailable", { stat = "Sum" }],
            [".", "WebhookInternalErrors", { stat = "Sum" }],
          ]
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 6
        width  = 24
        height = 6
        properties = {
          title  = "Oldest unfinished command age"
          region = var.region
          period = 60
          metrics = [
            ["${local.name}/Outbox", "OldestPendingAgeSeconds", { stat = "Maximum" }],
          ]
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 12
        width  = 24
        height = 6
        properties = {
          title  = "Recording and retention outcomes"
          region = var.region
          period = 60
          metrics = [
            ["${local.name}/Recording", "RecordingIngestionRejected", { stat = "Sum" }],
            [".", "RecordingIngestionRetries", { stat = "Sum" }],
            ["${local.name}/Retention", "RetentionCycleFailures", { stat = "Sum" }],
            [".", "RetentionDeleteRetries", { stat = "Sum" }],
            [".", "RetentionCycleCompleted", { stat = "Sum" }],
          ]
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 18
        width  = 24
        height = 6
        properties = {
          title  = "API admission and failures"
          region = var.region
          period = 300
          metrics = [
            ["${local.name}/API", "APIRateLimitAllowed", { stat = "Sum" }],
            [".", "APIRateLimitRejected", { stat = "Sum" }],
            [".", "APIRateLimitUnavailable", { stat = "Sum" }],
            [".", "APIAuthenticationRejected", { stat = "Sum" }],
            [".", "APIRequestFailures", { stat = "Sum" }],
          ]
        }
      }
    ]
  })
}


# Signed Twilio webhook ingress outcomes; patterns are stable, identifier-free
# text events so logging format prefixes do not affect metric extraction.
resource "aws_cloudwatch_log_metric_filter" "webhook_accepted" {
  name           = "${local.name}-webhook-accepted"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = "outcome=accepted"

  metric_transformation {
    name          = "WebhookAccepted"
    namespace     = "${local.name}/ProviderWebhook"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "webhook_signature_rejected" {
  name           = "${local.name}-webhook-signature-rejected"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = "outcome=signature_rejected"

  metric_transformation {
    name          = "WebhookSignatureRejected"
    namespace     = "${local.name}/ProviderWebhook"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "webhook_rate_limited" {
  name           = "${local.name}-webhook-rate-limited"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = "outcome=rate_limited"

  metric_transformation {
    name          = "WebhookRateLimited"
    namespace     = "${local.name}/ProviderWebhook"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "webhook_admission_unavailable" {
  name           = "${local.name}-webhook-admission-unavailable"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = "outcome=admission_unavailable"

  metric_transformation {
    name          = "WebhookAdmissionUnavailable"
    namespace     = "${local.name}/ProviderWebhook"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "webhook_internal_error" {
  name           = "${local.name}-webhook-internal-error"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = "outcome=internal_error"

  metric_transformation {
    name          = "WebhookInternalErrors"
    namespace     = "${local.name}/ProviderWebhook"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "webhook_account_scope_rejected" {
  name           = "${local.name}-webhook-account-scope-rejected"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = "outcome=account_scope_rejected"

  metric_transformation {
    name          = "WebhookAccountScopeRejected"
    namespace     = "${local.name}/ProviderWebhook"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "recording_ingestion_rejected_api" {
  name           = "${local.name}-recording-ingestion-rejected-api"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = "recording_ingestion_rejected"

  metric_transformation {
    name          = "RecordingIngestionRejected"
    namespace     = "${local.name}/Recording"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "recording_ingestion_rejected_retention" {
  name           = "${local.name}-recording-ingestion-rejected-retention"
  log_group_name = aws_cloudwatch_log_group.retention.name
  pattern        = "recording_ingestion_rejected"

  metric_transformation {
    name          = "RecordingIngestionRejected"
    namespace     = "${local.name}/Recording"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "recording_ingestion_retries_api" {
  name           = "${local.name}-recording-ingestion-retries-api"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = "recording_ingestion_retry_scheduled"

  metric_transformation {
    name          = "RecordingIngestionRetries"
    namespace     = "${local.name}/Recording"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_log_metric_filter" "recording_ingestion_retries_retention" {
  name           = "${local.name}-recording-ingestion-retries-retention"
  log_group_name = aws_cloudwatch_log_group.retention.name
  pattern        = "recording_ingestion_retry_scheduled"

  metric_transformation {
    name          = "RecordingIngestionRetries"
    namespace     = "${local.name}/Recording"
    value         = "1"
    default_value = 0
  }
}

resource "aws_cloudwatch_metric_alarm" "webhook_internal_errors" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-webhook-internal-errors"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "WebhookInternalErrors"
  namespace           = "${local.name}/ProviderWebhook"
  period              = 60
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_description   = "A signed-provider webhook reached an internal error response."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "webhook_admission_unavailable" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-webhook-admission-unavailable"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "WebhookAdmissionUnavailable"
  namespace           = "${local.name}/ProviderWebhook"
  period              = 60
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_description   = "Provider webhook admission failed closed because the rate-limit store was unavailable."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "webhook_signature_rejected" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-webhook-signature-rejected"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "WebhookSignatureRejected"
  namespace           = "${local.name}/ProviderWebhook"
  period              = 300
  statistic           = "Sum"
  threshold           = 10
  treat_missing_data  = "notBreaching"
  alarm_description   = "Ten or more provider webhook signatures were rejected in five minutes."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "webhook_account_scope_rejected" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-webhook-account-scope-rejected"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "WebhookAccountScopeRejected"
  namespace           = "${local.name}/ProviderWebhook"
  period              = 300
  statistic           = "Sum"
  threshold           = 10
  treat_missing_data  = "notBreaching"
  alarm_description   = "Ten or more signed callbacks named a different configured Twilio account in five minutes; verify account configuration and callback routing."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "recording_ingestion_rejected" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-recording-ingestion-rejected"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "RecordingIngestionRejected"
  namespace           = "${local.name}/Recording"
  period              = 300
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_description   = "A completed recording was rejected by the safe media validation pipeline; inspect the stable sanitized error category."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "recording_ingestion_retries" {
  count               = var.enable_live_twilio ? 1 : 0
  alarm_name          = "${local.name}-recording-ingestion-retries"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "RecordingIngestionRetries"
  namespace           = "${local.name}/Recording"
  period              = 900
  statistic           = "Sum"
  threshold           = 5
  treat_missing_data  = "notBreaching"
  alarm_description   = "Five or more recording ingestion retries were scheduled in fifteen minutes; inspect sanitized exception-type categories and durable retry state."
  alarm_actions       = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  ok_actions          = var.alarm_sns_topic_arn == null ? [] : [var.alarm_sns_topic_arn]
  tags                = local.common_tags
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

