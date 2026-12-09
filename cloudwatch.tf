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
        height = 6
        properties = {
          query   = "SOURCE \"${var.log_group_name}\" \n| fields @timestamp, identity.arn, input.inputTokenCount, output.outputTokenCount\n| filter schemaType = \"ModelInvocationLog\"\n| stats \n    count(*) as Invocations,\n    sum(input.inputTokenCount) as InputTokens,\n    sum(output.outputTokenCount) as OutputTokens,\n    sum(input.inputTokenCount + output.outputTokenCount) as UsageTotalTokens\n  by identity.arn"
          region  = var.aws_region
          stacked = false
          view    = "table"
          title   = "Token Usage by User"
        }
      },
      {
        type   = "log"
        x      = 0
        y      = 6
        width  = 24
        height = 6
        properties = {
          query   = "SOURCE \"${var.log_group_name}\" \n| fields @timestamp, identity.arn, input.inputTokenCount, output.outputTokenCount\n| filter schemaType = \"ModelInvocationLog\"\n| stats \n    count(*) as Invocations,\n    sum(input.inputTokenCount) as InputTokens,\n    sum(output.outputTokenCount) as OutputTokens,\n    sum(input.inputTokenCount + output.outputTokenCount) as UsageTotalTokens"
          region  = var.aws_region
          stacked = false
          view    = "number"
          title   = "Total Usage (All Users)"
        }
      }
    ]
  })
}

resource "aws_lambda_permission" "allow_cloudwatch_logs" {

  statement_id = "AllowExecutionFromCloudWatch"
  action = "lambda:InvokeFunction"
  function_name = aws_lambda_function.usage_processor.function_name
  principal = "logs.amazonaws.com"
  source_arn = "${aws_cloudwatch_log_group.bedrock_logs.arn}:*"
}