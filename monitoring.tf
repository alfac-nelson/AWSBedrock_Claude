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
locals {
  usage_log_group  = "/aws/lambda/${var.resource_prefix}usage-processor"
  budget_log_group = "/aws/lambda/${var.resource_prefix}budget-sync"
}

resource "aws_cloudwatch_dashboard" "bedrock_metrics" {
  dashboard_name = var.dashboard_name

  dashboard_body = jsonencode({
    widgets = [

      # ---------------- USAGE ----------------
      {
        type   = "text"
        x      = 0
        y      = 0
        width  = 24
        height = 1
        properties = {
          markdown = "## Usage"
        }
      },
      {
        type   = "log"
        x      = 0
        y      = 1
        width  = 24
        height = 8
        properties = {
          query   = "SOURCE logGroups(name: [\"${local.usage_log_group}\", \"${local.budget_log_group}\"]) \n| filter ispresent(user)\n| stats\n    latest(invocations) as `Token Invocation`,\n    latest(usage) as `Tokens(Used/Allowed)`,\n    latest(user_allowed) - latest(total_tokens) as `RemainingTokens(Allowed-Used)`,\n    latest(total_tokens) * ${var.cost_per_token} as `Cost in YEN`,\n    latest(team) as `Team Name`,\n    latest(team_usage) as `Team Token(Used/Allowed)`\n  by user\n| sort user"
          region  = var.aws_region
          stacked = false
          view    = "table"
          title   = "Token Usage and Cost by User (this month, ${var.currency_code})"
        }
      },
      {
        type   = "log"
        x      = 0
        y      = 9
        width  = 12
        height = 8
        properties = {
          query   = "SOURCE \"${local.usage_log_group}\" \n| filter ispresent(total_tokens)\n| stats\n    sum(input_tokens) as `Input Tokens`,\n    sum(output_tokens) as `Output Tokens`,\n    sum(cache_read_tokens) as `Cache Read Tokens`,\n    sum(cache_write_tokens) as `Cache Write Tokens`\n  by user\n| sort user"
          region  = var.aws_region
          stacked = false
          view    = "table"
          title   = "Input / output / cache tokens by user (dashboard time range)"
        }
      },
      {
        type   = "log"
        x      = 12
        y      = 9
        width  = 12
        height = 8
        properties = {
          query   = "SOURCE \"${local.usage_log_group}\" \n| filter ispresent(team) and ispresent(total_tokens)\n| stats\n    sum(input_tokens) as `Input Tokens`,\n    sum(output_tokens) as `Output Tokens`,\n    sum(cache_read_tokens) as `Cache Read Tokens`,\n    sum(cache_write_tokens) as `Cache Write Tokens`\n  by team\n| sort team"
          region  = var.aws_region
          stacked = false
          view    = "table"
          title   = "Input / output / cache tokens by team (dashboard time range)"
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 17
        width  = 12
        height = 6
        properties = {
          metrics = [
            [{ expression = "SEARCH('{BedrockQuota,User} MetricName=\"UserPercentUsed\"', 'Maximum', 300)", id = "e1" }]
          ]
          view    = "timeSeries"
          stacked = false
          region  = var.aws_region
          period  = 300
          title   = "Budget used % by user"
          yAxis   = { left = { min = 0 } }
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 17
        width  = 12
        height = 6
        properties = {
          metrics = [
            [{ expression = "SEARCH('{BedrockQuota,Team} MetricName=\"TeamUsageTokens\"', 'Maximum', 300)", id = "e1" }],
            [{ expression = "SEARCH('{BedrockQuota,Team} MetricName=\"TeamBudgetTokens\"', 'Maximum', 300)", id = "e2" }]
          ]
          view    = "timeSeries"
          stacked = false
          region  = var.aws_region
          period  = 300
          title   = "Team tokens used vs budget"
          yAxis   = { left = { min = 0 } }
        }
      },

      # ---------------- HEALTH ----------------
      {
        type   = "text"
        x      = 0
        y      = 23
        width  = 24
        height = 1
        properties = {
          markdown = "## Health (Bedrock, all models)"
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 24
        width  = 6
        height = 6
        properties = {
          metrics = [["AWS/Bedrock", "Invocations", { stat = "Sum" }]]
          view    = "timeSeries"
          stacked = false
          region  = var.aws_region
          period  = 300
          title   = "Invocations"
        }
      },
      {
        type   = "metric"
        x      = 6
        y      = 24
        width  = 6
        height = 6
        properties = {
          metrics = [["AWS/Bedrock", "InvocationThrottles", { stat = "Sum" }]]
          view    = "timeSeries"
          stacked = false
          region  = var.aws_region
          period  = 300
          title   = "Throttles"
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 24
        width  = 6
        height = 6
        properties = {
          metrics = [
            ["AWS/Bedrock", "InvocationLatency", { stat = "Average" }],
            ["AWS/Bedrock", "InvocationLatency", { stat = "p90" }]
          ]
          view    = "timeSeries"
          stacked = false
          region  = var.aws_region
          period  = 300
          title   = "Latency (ms)"
        }
      },
      {
        type   = "metric"
        x      = 18
        y      = 24
        width  = 6
        height = 6
        properties = {
          metrics = [
            ["AWS/Bedrock", "InvocationClientErrors", { stat = "Sum" }],
            ["AWS/Bedrock", "InvocationServerErrors", { stat = "Sum" }]
          ]
          view    = "timeSeries"
          stacked = false
          region  = var.aws_region
          period  = 300
          title   = "Errors"
        }
      },

      # ---------------- CONTROL ----------------
      {
        type   = "text"
        x      = 0
        y      = 30
        width  = 24
        height = 1
        properties = {
          markdown = "## Control"
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 31
        width  = 8
        height = 6
        properties = {
          metrics = [
            [{ expression = "FILL(SEARCH('{BedrockQuota,User} MetricName=\"Blocked\"', 'Maximum', 60), REPEAT)", id = "e1" }]
          ]
          view   = "singleValue"
          region = var.aws_region
          period = 60
          title  = "User status (1 = blocked, 0 = active)"
        }
      },
      {
        type   = "metric"
        x      = 8
        y      = 31
        width  = 4
        height = 6
        properties = {
          metrics = [
            [{ expression = "FILL(SEARCH('{BedrockQuota,Team} MetricName=\"Blocked\"', 'Maximum', 60), REPEAT)", id = "e1" }]
          ]
          view   = "singleValue"
          region = var.aws_region
          period = 60
          title  = "Team status (1 = blocked)"
        }
      },
      {
        type   = "alarm"
        x      = 12
        y      = 31
        width  = 12
        height = 6
        properties = {
          title = "Quota alarms (70% / 90%)"
          alarms = concat(
            [for a in aws_cloudwatch_metric_alarm.usage_70 : a.arn],
            [for a in aws_cloudwatch_metric_alarm.usage_90 : a.arn]
          )
        }
      },
      {
        type   = "log"
        x      = 0
        y      = 37
        width  = 24
        height = 8
        properties = {
          query   = "SOURCE \"${local.budget_log_group}\" \n| filter event = \"budget_change\"\n| fields @timestamp, entity, change, budget_tokens\n| sort @timestamp desc\n| limit 20"
          region  = var.aws_region
          stacked = false
          view    = "table"
          title   = "Last budget changes"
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

resource "aws_cloudwatch_metric_alarm" "usage_100" {
  for_each = toset(var.bedrock_users)

  alarm_name          = "${var.resource_prefix}quota-100-${each.key}"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "UserPercentUsed"
  namespace           = "BedrockQuota"
  period              = 300
  statistic           = "Maximum"
  threshold           = 100
  alarm_description   = "100 percent quota used"

  dimensions = {
    User = each.key
  }

  alarm_actions = [
    aws_sns_topic.quota_alerts.arn
  ]
}

resource "aws_cloudwatch_metric_alarm" "team_usage_70" {
  for_each = local.teams

  alarm_name          = "${var.resource_prefix}team-quota-70-${each.key}"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "TeamPercentUsed"
  namespace           = "BedrockQuota"
  period              = 300
  statistic           = "Maximum"
  threshold           = 70
  alarm_description   = "70 percent team quota used"

  dimensions = {
    Team = each.key
  }

  alarm_actions = [
    aws_sns_topic.quota_alerts.arn
  ]
}

resource "aws_cloudwatch_metric_alarm" "team_usage_90" {
  for_each = local.teams

  alarm_name          = "${var.resource_prefix}team-quota-90-${each.key}"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "TeamPercentUsed"
  namespace           = "BedrockQuota"
  period              = 300
  statistic           = "Maximum"
  threshold           = 90
  alarm_description   = "90 percent team quota used"

  dimensions = {
    Team = each.key
  }

  alarm_actions = [
    aws_sns_topic.quota_alerts.arn
  ]
}

resource "aws_cloudwatch_metric_alarm" "team_usage_100" {
  for_each = local.teams

  alarm_name          = "${var.resource_prefix}team-quota-100-${each.key}"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "TeamPercentUsed"
  namespace           = "BedrockQuota"
  period              = 300
  statistic           = "Maximum"
  threshold           = 100
  alarm_description   = "100 percent team quota used"

  dimensions = {
    Team = each.key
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
