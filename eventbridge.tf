resource "aws_cloudwatch_event_rule" "quota_alarm" {
  name = "${var.resource_prefix}quota-alarm"

  event_pattern = jsonencode({
    source = [
      "aws.cloudwatch"
    ]

    resources = [
      aws_cloudwatch_metric_alarm.usage_100.arn
    ]

    detail-type = [
      "CloudWatch Alarm State Change"
    ]

    detail = {
      state = {
        value = [
          "ALARM"
        ]
      }
    }
  })
}

resource "aws_cloudwatch_event_target" "quota_enforcer" {
  rule      = aws_cloudwatch_event_rule.quota_alarm.name
  target_id = "quota-enforcer"
  arn = aws_lambda_function.quota_enforcer.arn
}

resource "aws_lambda_permission" "eventbridge_enforcer" {
  statement_id  = "AllowEventBridgeInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.quota_enforcer.function_name
  principal = "events.amazonaws.com"
  source_arn = aws_cloudwatch_event_rule.quota_alarm.arn
}