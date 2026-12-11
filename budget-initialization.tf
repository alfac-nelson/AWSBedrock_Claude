# Currency settings, read by the Lambdas at runtime. Seeded once; edit this item in the DynamoDB console afterwards.
resource "aws_dynamodb_table_item" "currency_config" {
  table_name = aws_dynamodb_table.usage_ledger.name
  hash_key   = aws_dynamodb_table.usage_ledger.hash_key
  range_key  = aws_dynamodb_table.usage_ledger.range_key

  item = jsonencode({
    entity_id      = { S = "CONFIG" }
    period         = { S = "SETTINGS" }
    currency_code  = { S = var.currency_code }
    cost_per_token = { N = tostring(var.cost_per_token) }
  })

  lifecycle {
    ignore_changes = [item]
  }
}

# One profile row per user: token limit, team, and current-month usage.
# Usage fields are written by the Lambdas, so Terraform only seeds the row once.
resource "aws_dynamodb_table_item" "user_profile" {
  for_each = local.user_budget_tokens

  table_name = aws_dynamodb_table.usage_ledger.name
  hash_key   = aws_dynamodb_table.usage_ledger.hash_key
  range_key  = aws_dynamodb_table.usage_ledger.range_key

  item = jsonencode(merge(
    {
      entity_id     = { S = each.key }
      period        = { S = "PROFILE" }
      budget_tokens = { N = tostring(each.value) }
      type          = { S = "user" }
    },
    contains(keys(local.team_membership), each.key) ? { team_id = { S = local.team_membership[each.key] } } : {}
  ))

  lifecycle {
    ignore_changes = [item]
  }
}
