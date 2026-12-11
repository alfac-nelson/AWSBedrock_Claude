resource "aws_cloudwatch_event_rule" "monthly_reset" {
  name = "${var.resource_prefix}monthly-reset"

  schedule_expression = "cron(0 0 1 * ? *)"
}

resource "aws_cloudwatch_event_target" "restorer" {

  rule      = aws_cloudwatch_event_rule.monthly_reset.name
  target_id = "quota-restorer"
  arn       = aws_lambda_function.quota_restorer.arn
}

resource "aws_lambda_permission" "restorer_event" {

  statement_id  = "AllowEventBridgeMonthlyReset"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.quota_restorer.function_name

  principal = "events.amazonaws.com"

  source_arn = aws_cloudwatch_event_rule.monthly_reset.arn
}