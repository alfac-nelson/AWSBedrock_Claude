data "archive_file" "budget_sync_zip" {
  type        = "zip"
  source_file = "${path.module}/lambda/budget_sync.py"
  output_path = "${path.module}/lambda/budget_sync.zip"
}

resource "aws_lambda_function" "budget_sync" {
  filename         = data.archive_file.budget_sync_zip.output_path
  source_code_hash = data.archive_file.budget_sync_zip.output_base64sha256
  function_name    = "${var.resource_prefix}budget-sync"
  role             = aws_iam_role.lambda_role.arn
  runtime          = "python3.12"
  handler          = "budget_sync.lambda_handler"
  timeout          = 60

  environment {
    variables = {
      LEDGER_TABLE  = aws_dynamodb_table.usage_ledger.name
      SNS_TOPIC_ARN = aws_sns_topic.quota_alerts.arn
    }
  }
}

resource "aws_lambda_event_source_mapping" "budget_sync" {
  event_source_arn  = aws_dynamodb_table.usage_ledger.stream_arn
  function_name     = aws_lambda_function.budget_sync.arn
  starting_position = "LATEST"
  batch_size        = 10
}
