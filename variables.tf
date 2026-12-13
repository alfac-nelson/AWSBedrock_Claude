variable "aws_region" {
  description = "AWS region for all resources"
  type        = string
  default     = "us-east-1"
}

variable "aws_profile" {
  description = "AWS CLI profile to use"
  type        = string
  default     = "aflac"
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
