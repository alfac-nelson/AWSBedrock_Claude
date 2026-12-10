# Budget Initialization in DynamoDB
# This sets the monthly token budget for the user

resource "aws_dynamodb_table_item" "user_budget" {
  table_name = aws_dynamodb_table.budgets.name
  hash_key   = aws_dynamodb_table.budgets.hash_key

  item = jsonencode({
    entity_id = {
      S = var.iam_user_name
    }
    budget = {
      N = tostring(var.user_monthly_token_budget)
    }
    type = {
      S = "user"
    }
    created_at = {
      S = timestamp()
    }
  })

  lifecycle {
    ignore_changes = [item]
  }
}
