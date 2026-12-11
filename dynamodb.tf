# Single table for settings, budgets, usage, and processed-event markers.
#   entity_id = "CONFIG",               period = "SETTINGS" -> currency_code, cost_per_token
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
