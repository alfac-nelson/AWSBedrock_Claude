data "archive_file" "processor_zip" {

  type = "zip"
  source_file = "${path.module}/lambda/usage_processor.py"
  output_path = "${path.module}/lambda/usage_processor.zip"
}

resource "aws_lambda_function" "usage_processor" {

  filename = data.archive_file.processor_zip.output_path
  source_code_hash = data.archive_file.processor_zip.output_base64sha256
  function_name = "${var.resource_prefix}usage-processor"
  role = aws_iam_role.lambda_role.arn
  runtime = "python3.12"
  handler = "usage_processor.lambda_handler"
  timeout = 60

  environment {
    variables = {
      LEDGER_TABLE = aws_dynamodb_table.usage_ledger.name
      BUDGET_TABLE = aws_dynamodb_table.budgets.name
      EVENTS_TABLE = aws_dynamodb_table.processed_events.name
    }
  }
}