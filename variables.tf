variable "aws_region" {
  description = "AWS region for all resources"
  type        = string
  default     = "us-east-1"
}

variable "aws_profile" {
  description = "AWS CLI profile to use"
  type        = string
  default     = "default"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "POC"
}

variable "resource_prefix" {
  description = "Prefix for all resource names"
  type        = string
  default     = "aflac-"
}

variable "resource_suffix" {
  description = "Suffix for Terraform-managed resources"
  type        = string
  default     = "-terraform"
}

variable "project_tag" {
  description = "Project tag value for all resources"
  type        = string
  default     = "Pace-Aflac-POC"
}

variable "iam_user_name" {
  description = "IAM user name for Bedrock access"
  type        = string
  default     = "aflac-bedrock-claude-nelson-terraform"
}

variable "lambda_function_name" {
  description = "Lambda function name for quota enforcement"
  type        = string
  default     = "aflac-quota-enforcer-terraform"
}

variable "log_group_name" {
  description = "CloudWatch log group for Bedrock invocations"
  type        = string
  default     = "aflac-bedrock-claude-terraform"
}

variable "sns_topic_name" {
  description = "SNS topic name for quota alerts"
  type        = string
  default     = "aflac-bedrock-quota-alerts-terraform"
}

variable "dashboard_name" {
  description = "CloudWatch dashboard name"
  type        = string
  default     = "bedrock-claude-invocation-metrics-terraform"
}

variable "subscription_filter_name" {
  description = "CloudWatch Subscription Filter name"
  type        = string
  default     = "aflac-token-quota-monitor-terraform"
}

variable "email_address" {
  description = "Email address for SNS notifications"
  type        = string
  default     = "nelson.retnam@ust.com"
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention period in days"
  type        = number
  default     = 7
}

variable "lambda_timeout" {
  description = "Lambda function timeout in seconds"
  type        = number
  default     = 60
}

variable "lambda_memory" {
  description = "Lambda function memory in MB"
  type        = number
  default     = 256
}

output "usage_processor_name" {
  description = "Usage Processor Lambda name"
  value       = aws_lambda_function.usage_processor.function_name
}

output "usage_processor_arn" {
  description = "Usage Processor Lambda ARN"
  value       = aws_lambda_function.usage_processor.arn
}

output "quota_enforcer_name" {
  description = "Quota Enforcer Lambda name"
  value       = aws_lambda_function.quota_enforcer.function_name
}

output "quota_enforcer_arn" {
  description = "Quota Enforcer Lambda ARN"
  value       = aws_lambda_function.quota_enforcer.arn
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

output "processed_events_table_name" {
  description = "Processed Events DynamoDB table"
  value       = aws_dynamodb_table.processed_events.name
}

output "processed_events_table_arn" {
  description = "Processed Events DynamoDB table ARN"
  value       = aws_dynamodb_table.processed_events.arn
}

output "budgets_table_name" {
  description = "Budgets DynamoDB table"
  value       = aws_dynamodb_table.budgets.name
}

output "budgets_table_arn" {
  description = "Budgets DynamoDB table ARN"
  value       = aws_dynamodb_table.budgets.arn
}

output "quota_alarm_rule_name" {
  description = "EventBridge rule for quota alarms"
  value       = aws_cloudwatch_event_rule.quota_alarm.name
}

output "quota_alarm_rule_arn" {
  description = "EventBridge rule ARN for quota alarms"
  value       = aws_cloudwatch_event_rule.quota_alarm.arn
}

output "monthly_reset_rule_name" {
  description = "Monthly reset EventBridge rule"
  value       = aws_cloudwatch_event_rule.monthly_reset.name
}

output "monthly_reset_rule_arn" {
  description = "Monthly reset EventBridge rule ARN"
  value       = aws_cloudwatch_event_rule.monthly_reset.arn
}

output "quota_alarm_70_arn" {
  description = "70 percent usage alarm ARN"
  value       = aws_cloudwatch_metric_alarm.usage_70.arn
}

output "quota_alarm_90_arn" {
  description = "90 percent usage alarm ARN"
  value       = aws_cloudwatch_metric_alarm.usage_90.arn
}

output "quota_alarm_100_arn" {
  description = "100 percent usage alarm ARN"
  value       = aws_cloudwatch_metric_alarm.usage_100.arn
}

output "bedrock_logging_role_arn" {
  description = "IAM role used by Bedrock to publish invocation logs"
  value       = aws_iam_role.bedrock_logging.arn
}
