# Seeds the user's monthly token budget in the usage ledger table

resource "aws_dynamodb_table_item" "user_budget" {
  table_name = aws_dynamodb_table.usage_ledger.name
  hash_key   = aws_dynamodb_table.usage_ledger.hash_key
  range_key  = aws_dynamodb_table.usage_ledger.range_key

  item = jsonencode({
    entity_id  = { S = var.iam_user_name }
    period     = { S = "BUDGET" }
    budget     = { N = tostring(var.user_monthly_token_budget) }
    type       = { S = "user" }
    created_at = { S = timestamp() }
  })

  lifecycle {
    ignore_changes = [item]
  }
}
