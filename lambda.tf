# Archive Lambda function code
data "archive_file" "lambda_zip" {
  type        = "zip"
  source_file = "${path.module}/lambda/quota_enforcer.py"
  output_path = "${path.module}/lambda/quota_enforcer.zip"
}

# Lambda Function
resource "aws_lambda_function" "quota_enforcer" {
  filename         = data.archive_file.lambda_zip.output_path
  function_name    = var.lambda_function_name
  role             = aws_iam_role.lambda_role.arn
  handler          = "quota_enforcer.lambda_handler"
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256
  runtime          = "python3.12"
  timeout          = var.lambda_timeout
  memory_size      = var.lambda_memory

  environment {
    variables = {
      ALLOWED_TOKENS  = jsonencode({ (var.iam_user_name) = 100 })
      SNS_TOPIC_ARN   = aws_sns_topic.quota_alerts.arn
      USAGE_LOG_GROUP = var.log_group_name
    }
  }

  lifecycle {
    ignore_changes = [environment]
  }

  tags = {
    Name        = var.lambda_function_name
    Description = "Enforces token quota for Bedrock users"
  }
}

# Lambda Permission for CloudWatch Logs to invoke
resource "aws_lambda_permission" "allow_cloudwatch" {
  statement_id  = "AllowExecutionFromCloudWatchLogs"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.quota_enforcer.function_name
  principal     = "logs.amazonaws.com"
  source_arn    = "${aws_cloudwatch_log_group.bedrock_logs.arn}:*"
}
