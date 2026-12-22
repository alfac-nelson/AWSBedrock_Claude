# Single table for budgets, usage, and processed-event markers.
#   entity_id = <user> or "TEAM#<team>", period = "PROFILE"  -> token budget, team, current-month usage
#   entity_id = "EVENT#<id>",            period = "EVENT"    -> dedup marker (expires via TTL)
resource "aws_dynamodb_table" "usage_ledger" {
  name         = "${var.resource_prefix}usage-ledger"
  billing_mode = "PAY_PER_REQUEST"

  hash_key  = "entity_id"
  range_key = "period"

  attribute {
    name = "entity_id"
    type = "S"
  }

  attribute {
    name = "period"
    type = "S"
  }

  ttl {
    attribute_name = "expiry"
    enabled        = true
  }

  stream_enabled   = true
  stream_view_type = "NEW_AND_OLD_IMAGES"

  tags = {
    Name = "${var.resource_prefix}usage-ledger"
  }
}

# Budgets come from var.budgets (terraform.tfvars). Terraform uses them to create rows for new
# users/teams. ignore_changes below keeps Terraform from overwriting values the limits workflow
# applies to existing rows.
locals {
  teams = var.budgets.teams

  team_member_token_budgets = merge([
    for name, team in local.teams : {
      for member, limit in team.members : member => limit
    }
  ]...)

  # Standalone users get their budget from var.budgets; team members are covered by the team map.
  user_budget_tokens = merge(
    { for user in var.bedrock_users : user => var.budgets.users[user] if !contains(keys(local.team_member_token_budgets), user) },
    local.team_member_token_budgets
  )

  team_membership = merge([
    for name, team in local.teams : {
      for member in keys(team.members) : member => name
    }
  ]...)
}

# Team profile row; members lists the IAM users blocked together when the team is exhausted
resource "aws_dynamodb_table_item" "team_budget" {
  for_each = local.teams

  table_name = aws_dynamodb_table.usage_ledger.name
  hash_key   = aws_dynamodb_table.usage_ledger.hash_key
  range_key  = aws_dynamodb_table.usage_ledger.range_key

  item = jsonencode({
    entity_id     = { S = "TEAM#${each.key}" }
    period        = { S = "PROFILE" }
    budget_tokens = { N = tostring(each.value.budget) }
    members       = { L = [for member in keys(each.value.members) : { S = member }] }
    type          = { S = "team" }
  })

  lifecycle {
    ignore_changes = [item]

    precondition {
      condition     = sum(concat([0], values(each.value.members))) <= each.value.budget
      error_message = "Team ${each.key} budget is ${each.value.budget}, but member limits add up to ${sum(concat([0], values(each.value.members)))}. Reduce member limits by ${sum(concat([0], values(each.value.members))) - each.value.budget}."
    }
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

# Read by apply_budgets.py through `terraform output -json budgets`, so the budget step does not
# need `terraform console` (which held the state lock and hung the workflow).
output "budgets" {
  description = "Token budgets from terraform.tfvars, written to DynamoDB by the limits workflow"
  value       = var.budgets
}
