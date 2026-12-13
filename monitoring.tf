# SNS Topic for quota alerts
resource "aws_sns_topic" "quota_alerts" {
  name = var.sns_topic_name

  tags = {
    Name        = var.sns_topic_name
    Description = "SNS topic for Bedrock quota exceeded alerts"
  }
}

# SNS Email Subscription
resource "aws_sns_topic_subscription" "email_subscription" {
  topic_arn = aws_sns_topic.quota_alerts.arn
  protocol  = "email"
  endpoint  = var.email_address
}

# CloudWatch Log Group for Bedrock invocations
resource "aws_cloudwatch_log_group" "bedrock_logs" {
  name              = var.log_group_name
  retention_in_days = var.log_retention_days

  tags = {
    Name        = var.log_group_name
    Description = "Bedrock Claude invocation logs"
  }
}

# CloudWatch Subscription Filter to trigger Lambda
resource "aws_cloudwatch_log_subscription_filter" "lambda_trigger" {
  name            = var.subscription_filter_name
  log_group_name  = aws_cloudwatch_log_group.bedrock_logs.name
  filter_pattern  = "{ $.identity.arn = \"*\" }"
  destination_arn = aws_lambda_function.usage_processor.arn

}

# CloudWatch Dashboard
resource "aws_cloudwatch_dashboard" "bedrock_metrics" {
  dashboard_name = var.dashboard_name

  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "log"
        x      = 0
        y      = 0
        width  = 24
        height = 8
        properties = {
          query   = "SOURCE \"/aws/lambda/${var.resource_prefix}usage-processor\" \n| stats\n    latest(invocations) as Invocations,\n    latest(usage) as UsedOfAllowed,\n    latest(total_tokens) / latest(user_allowed) * 100 as PercentUsed,\n    latest(user_allowed) - latest(total_tokens) as RemainingTokens,\n    latest(cost) as Cost,\n    latest(team) as Team,\n    latest(team_usage) as TeamUsedOfAllowed\n  by user\n| sort user"
          region  = var.aws_region
          stacked = false
          view    = "table"
          title   = "Token Usage and Cost by User (this month, ${var.currency_code})"
        }
      }
    ]
  })
}

resource "aws_lambda_permission" "allow_cloudwatch_logs" {

  statement_id  = "AllowExecutionFromCloudWatch"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.usage_processor.function_name
  principal     = "logs.amazonaws.com"
  source_arn    = "${aws_cloudwatch_log_group.bedrock_logs.arn}:*"
}

resource "aws_cloudwatch_metric_alarm" "usage_70" {
  for_each = toset(var.bedrock_users)

  alarm_name          = "${var.resource_prefix}quota-70-${each.key}"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "UserPercentUsed"
  namespace           = "BedrockQuota"
  period              = 300
  statistic           = "Maximum"
  threshold           = 70
  alarm_description   = "70 percent quota used"

  dimensions = {
    User = each.key
  }

  alarm_actions = [
    aws_sns_topic.quota_alerts.arn
  ]
}

resource "aws_cloudwatch_metric_alarm" "usage_90" {
  for_each = toset(var.bedrock_users)

  alarm_name          = "${var.resource_prefix}quota-90-${each.key}"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "UserPercentUsed"
  namespace           = "BedrockQuota"
  period              = 300
  statistic           = "Maximum"
  threshold           = 90
  alarm_description   = "90 percent quota used"

  dimensions = {
    User = each.key
  }

  alarm_actions = [
    aws_sns_topic.quota_alerts.arn
  ]
}

# Model invocation logging: Bedrock writes text invocation records (with token counts) to the log group
resource "aws_bedrock_model_invocation_logging_configuration" "bedrock_logging" {
  logging_config {
    text_data_delivery_enabled      = true
    image_data_delivery_enabled     = false
    embedding_data_delivery_enabled = false
    video_data_delivery_enabled     = false

    cloudwatch_config {
      log_group_name = aws_cloudwatch_log_group.bedrock_logs.name
      role_arn       = aws_iam_role.bedrock_logging.arn
    }
  }

  depends_on = [aws_iam_role_policy.bedrock_logging]
}
