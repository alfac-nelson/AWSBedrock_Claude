data "archive_file" "restorer_zip" {
  type        = "zip"
  source_file = "${path.module}/lambda/quota_restorer.py"
  output_path = "${path.module}/lambda/quota_restorer.zip"
}

resource "aws_lambda_function" "quota_restorer" {

  filename         = data.archive_file.restorer_zip.output_path
  function_name    = "${var.resource_prefix}quota-restorer"
  role             = aws_iam_role.lambda_role.arn
  handler          = "quota_restorer.lambda_handler"
  runtime          = "python3.12"

  source_code_hash = data.archive_file.restorer_zip.output_base64sha256

  timeout     = 60
  memory_size = 256

  environment {
    variables = {
      LEDGER_TABLE = aws_dynamodb_table.usage_ledger.name
    }
  }
}