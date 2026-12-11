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
