# Test Configuration with LOW BUDGET for Testing Quota Enforcement
# Rename to terraform.tfvars to use

aws_region  = "us-east-1"
aws_profile = "aflac"

environment     = "TEST"
resource_prefix = "aflac-"
resource_suffix = "-terraform-test"
project_tag     = "Pace-Aflac-TEST"

# Lambda Configuration
lambda_function_name = "aflac-quota-enforcer-terraform-test"
lambda_timeout       = 60
lambda_memory        = 256

# CloudWatch Configuration
log_group_name           = "aflac-bedrock-claude-terraform-test"
log_retention_days       = 7
dashboard_name           = "bedrock-claude-invocation-metrics-terraform-test"
subscription_filter_name = "aflac-token-quota-monitor-terraform-test"

# SNS Notifications
sns_topic_name = "aflac-bedrock-quota-alerts-terraform-test"
email_address  = "devanand.ts@ust.com"

# ============================================
# TEST BUDGET - SET LOW TO TRIGGER QUICKLY
# ============================================
# Average Claude Sonnet request: ~1,000-5,000 tokens
# This budget allows only 2-3 small requests before blocking

# Currency: change these two lines only, everything else derives from them
currency_code  = "JPY"
cost_per_token = 0.002007

# ============================================
# TOKEN BUDGETS (change these by pull request)
# ============================================
# users: standalone users, name => monthly tokens
# teams: shared budget per team; member caps must add up to no more than the team budget
budgets = {
  users = {}
  teams = {
    "alpha" = {
      budget = 1000
      members = {
        "aflac-bedrock-claude-boby-terraform-test"  = 510
        "aflac-bedrock-claude-wikky-terraform-test" = 490
      }
    }
  }
}
