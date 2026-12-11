data "archive_file" "processor_zip" {

  type        = "zip"
  source_file = "${path.module}/lambda/usage_processor.py"
  output_path = "${path.module}/lambda/usage_processor.zip"
}

resource "aws_lambda_function" "usage_processor" {

  filename         = data.archive_file.processor_zip.output_path
  source_code_hash = data.archive_file.processor_zip.output_base64sha256
  function_name    = "${var.resource_prefix}usage-processor"
  role             = aws_iam_role.lambda_role.arn
  runtime          = "python3.12"
  handler          = "usage_processor.lambda_handler"
  timeout          = 60

  environment {
    variables = {
      LEDGER_TABLE  = aws_dynamodb_table.usage_ledger.name
      SNS_TOPIC_ARN = aws_sns_topic.quota_alerts.arn
    }
  }
}

data "archive_file" "restorer_zip" {
  type        = "zip"
  source_file = "${path.module}/lambda/quota_restorer.py"
  output_path = "${path.module}/lambda/quota_restorer.zip"
}

resource "aws_lambda_function" "quota_restorer" {

  filename      = data.archive_file.restorer_zip.output_path
  function_name = "${var.resource_prefix}quota-restorer"
  role          = aws_iam_role.lambda_role.arn
  handler       = "quota_restorer.lambda_handler"
  runtime       = "python3.12"

  source_code_hash = data.archive_file.restorer_zip.output_base64sha256

  timeout     = 60
  memory_size = 256

  environment {
    variables = {
      LEDGER_TABLE = aws_dynamodb_table.usage_ledger.name
    }
  }
}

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
