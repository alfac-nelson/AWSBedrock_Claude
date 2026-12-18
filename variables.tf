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
  default     = "-terraform-test"
}

variable "project_tag" {
  description = "Project tag value for all resources"
  type        = string
  default     = "Pace-Aflac-POC"
}

variable "bedrock_users" {
  description = "IAM users with Bedrock access. Each gets its own monthly budget."
  type        = list(string)
  default = [
    "aflac-bedrock-claude-boby-terraform-test",
    "aflac-bedrock-claude-wikky-terraform-test",
  ]
}

variable "budgets" {
  description = "Monthly token budgets. users: standalone users (name => tokens). teams: shared team budget with a cap per member. Change these in terraform.tfvars through a pull request."
  type = object({
    users = map(number)
    teams = map(object({
      budget  = number
      members = map(number)
    }))
  })

  validation {
    condition     = alltrue([for limit in values(var.budgets.users) : limit > 0])
    error_message = "User budgets must be greater than 0."
  }

  validation {
    condition = alltrue([
      for team in values(var.budgets.teams) :
      team.budget > 0 && alltrue([for limit in values(team.members) : limit > 0])
    ])
    error_message = "Team budgets and member limits must be greater than 0."
  }

  validation {
    condition = alltrue([
      for team in values(var.budgets.teams) :
      sum(concat([0], values(team.members))) <= team.budget
    ])
    error_message = "For each team, member limits must add up to no more than the team budget."
  }
}

variable "lambda_function_name" {
  description = "Lambda function name for quota enforcement"
  type        = string
  default     = "aflac-quota-enforcer-terraform-test"
}

variable "log_group_name" {
  description = "CloudWatch log group for Bedrock invocations"
  type        = string
  default     = "aflac-bedrock-claude-terraform-test"
}

variable "sns_topic_name" {
  description = "SNS topic name for quota alerts"
  type        = string
  default     = "aflac-bedrock-quota-alerts-terraform-test"
}

variable "dashboard_name" {
  description = "CloudWatch dashboard name"
  type        = string
  default     = "bedrock-claude-invocation-metrics-terraform-test"
}

variable "subscription_filter_name" {
  description = "CloudWatch Subscription Filter name"
  type        = string
  default     = "aflac-token-quota-monitor-terraform-test"
}

variable "email_address" {
  description = "Email address for SNS notifications"
  type        = string
  default     = "devanand.ts@ust.com"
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

variable "currency_code" {
  description = "Currency used for cost, budgets and alerts (e.g. JPY, USD)"
  type        = string

  validation {
    condition     = can(regex("^[A-Z]{3}$", var.currency_code))
    error_message = "Use a 3-letter ISO currency code, e.g. JPY or USD"
  }
}

variable "cost_per_token" {
  description = "Cost of one token in currency_code. Token limits are converted to currency with this rate"
  type        = number

  validation {
    condition     = var.cost_per_token > 0
    error_message = "cost_per_token must be greater than 0"
  }
}

