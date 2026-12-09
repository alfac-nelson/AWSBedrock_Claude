data "archive_file" "enforcer_zip" {
  type        = "zip"
  source_file = "${path.module}/lambda/quota_enforcer.py"
  output_path = "${path.module}/lambda/quota_enforcer.zip"
}

resource "aws_lambda_function" "quota_enforcer" {

  filename = data.archive_file.enforcer_zip.output_path
  source_code_hash = data.archive_file.enforcer_zip.output_base64sha256
  function_name = "${var.resource_prefix}quota-enforcer"
  role = aws_iam_role.lambda_role.arn
  runtime = "python3.12"
  handler = "quota_enforcer.lambda_handler"
  timeout = 60

  environment {
    variables = {
      LEDGER_TABLE = aws_dynamodb_table.usage_ledger.name
      SNS_TOPIC_ARN = aws_sns_topic.quota_alerts.arn
    }
  }
}