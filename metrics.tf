resource "aws_cloudwatch_metric_alarm" "usage_70" {
  alarm_name          = "${var.resource_prefix}quota-70"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1

  metric_name = "UserPercentUsed"
  namespace   = "BedrockQuota"

  period    = 300
  statistic = "Maximum"

  threshold = 70

  alarm_description = "70 percent quota used"

  dimensions = {
    User = var.iam_user_name
  }

  alarm_actions = [
    aws_sns_topic.quota_alerts.arn
  ]
}

resource "aws_cloudwatch_metric_alarm" "usage_90" {
  alarm_name          = "${var.resource_prefix}quota-90"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1

  metric_name = "UserPercentUsed"
  namespace   = "BedrockQuota"

  period    = 300
  statistic = "Maximum"

  threshold = 90

  dimensions = {
    User = var.iam_user_name
  }

  alarm_actions = [
    aws_sns_topic.quota_alerts.arn
  ]
}

resource "aws_cloudwatch_metric_alarm" "usage_100" {
  alarm_name          = "${var.resource_prefix}quota-100"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1

  metric_name = "UserPercentUsed"
  namespace   = "BedrockQuota"

  period    = 300
  statistic = "Maximum"

  threshold = 100

  dimensions = {
    User = var.iam_user_name
  }

  alarm_actions = [
    aws_sns_topic.quota_alerts.arn
  ]
}