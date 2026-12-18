# IAM User Outputs
output "iam_user_names" {
  description = "IAM user names for Bedrock access"
  value       = keys(aws_iam_user.bedrock_user)
}

output "iam_user_arns" {
  description = "IAM user ARNs by user name"
  value       = { for k, u in aws_iam_user.bedrock_user : k => u.arn }
}

output "iam_access_key_ids" {
  description = "IAM access key IDs by user name (sensitive)"
  value       = { for k, a in aws_iam_access_key.bedrock_user_key : k => a.id }
  sensitive   = true
}

output "iam_secret_access_keys" {
  description = "IAM secret access keys by user name (sensitive)"
  value       = { for k, a in aws_iam_access_key.bedrock_user_key : k => a.secret }
  sensitive   = true
}

# Lambda Outputs
output "lambda_role_arn" {
  description = "Lambda execution role ARN"
  value       = aws_iam_role.lambda_role.arn
}

# CloudWatch Outputs
output "log_group_name" {
  description = "CloudWatch log group name"
  value       = aws_cloudwatch_log_group.bedrock_logs.name
}

output "log_group_arn" {
  description = "CloudWatch log group ARN"
  value       = aws_cloudwatch_log_group.bedrock_logs.arn
}

output "dashboard_url" {
  description = "CloudWatch Dashboard URL"
  value       = "https://console.aws.amazon.com/cloudwatch/home?region=${var.aws_region}#dashboards:name=${var.dashboard_name}"
}

# SNS Outputs
output "sns_topic_arn" {
  description = "SNS topic ARN for quota alerts"
  value       = aws_sns_topic.quota_alerts.arn
}

output "sns_topic_name" {
  description = "SNS topic name"
  value       = aws_sns_topic.quota_alerts.name
}
output "usage_processor_name" {
  description = "Usage Processor Lambda name"
  value       = aws_lambda_function.usage_processor.function_name
}

output "usage_processor_arn" {
  description = "Usage Processor Lambda ARN"
  value       = aws_lambda_function.usage_processor.arn
}

output "quota_restorer_name" {
  description = "Quota Restorer Lambda name"
  value       = aws_lambda_function.quota_restorer.function_name
}

output "quota_restorer_arn" {
  description = "Quota Restorer Lambda ARN"
  value       = aws_lambda_function.quota_restorer.arn
}

output "usage_ledger_table_name" {
  description = "Usage Ledger DynamoDB table"
  value       = aws_dynamodb_table.usage_ledger.name
}

output "usage_ledger_table_arn" {
  description = "Usage Ledger DynamoDB table ARN"
  value       = aws_dynamodb_table.usage_ledger.arn
}

output "monthly_reset_rule_name" {
  description = "Monthly reset EventBridge rule"
  value       = aws_cloudwatch_event_rule.monthly_reset.name
}

output "monthly_reset_rule_arn" {
  description = "Monthly reset EventBridge rule ARN"
  value       = aws_cloudwatch_event_rule.monthly_reset.arn
}

output "quota_alarm_70_arns" {
  description = "70 percent usage alarm ARNs by user name"
  value       = { for k, a in aws_cloudwatch_metric_alarm.usage_70 : k => a.arn }
}

output "quota_alarm_90_arns" {
  description = "90 percent usage alarm ARNs by user name"
  value       = { for k, a in aws_cloudwatch_metric_alarm.usage_90 : k => a.arn }
}

output "bedrock_logging_role_arn" {
  description = "IAM role used by Bedrock to publish invocation logs"
  value       = aws_iam_role.bedrock_logging.arn
}

# VS Code Configuration
output "vscode_config_instructions" {
  description = "Instructions for VS Code configuration"
  value       = <<-EOT
    To configure VS Code Claude Code:

    1. Get access keys (per user):
       terraform output -json iam_access_key_ids
       terraform output -json iam_secret_access_keys

    2. Update ~/.aws/credentials for each user:
       [aflac-terraform]
       aws_access_key_id = <access_key_id>
       aws_secret_access_key = <secret_access_key>

    3. Configure Bedrock in VS Code settings or via CLI:
       claude config bedrock --region ${var.aws_region} --profile aflac-boby
       claude config bedrock --region ${var.aws_region} --profile aflac-wikky

    4. Confirm SNS email subscription (check inbox: ${var.email_address})
  EOT
}
