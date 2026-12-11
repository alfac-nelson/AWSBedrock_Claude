locals {
  team_member_token_budgets = merge([
    for name, team in var.teams : {
      for member in team.members : member => team.per_user_budget
    }
  ]...)

  user_budget_tokens = merge(
    { for user in var.bedrock_users : user => var.user_monthly_token_budget },
    local.team_member_token_budgets
  )

  team_membership = merge([
    for name, team in var.teams : {
      for member in team.members : member => name
    }
  ]...)
}

# Team profile row; members lists the IAM users blocked together when the team is exhausted
resource "aws_dynamodb_table_item" "team_budget" {
  for_each = var.teams

  table_name = aws_dynamodb_table.usage_ledger.name
  hash_key   = aws_dynamodb_table.usage_ledger.hash_key
  range_key  = aws_dynamodb_table.usage_ledger.range_key

  item = jsonencode({
    entity_id     = { S = "TEAM#${each.key}" }
    period        = { S = "PROFILE" }
    budget_tokens = { N = tostring(each.value.budget) }
    members       = { L = [for member in each.value.members : { S = member }] }
    type          = { S = "team" }
  })

  lifecycle {
    ignore_changes = [item]
  }
}
