# Usage Ledger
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

  tags = {
    Name = "${var.resource_prefix}usage-ledger"
  }
}

# Processed Events
resource "aws_dynamodb_table" "processed_events" {
  name         = "${var.resource_prefix}processed-events"
  billing_mode = "PAY_PER_REQUEST"

  hash_key = "record_id"

  attribute {
    name = "record_id"
    type = "S"
  }

  ttl {
    attribute_name = "expiry"
    enabled        = true
  }

  tags = {
    Name = "${var.resource_prefix}processed-events"
  }
}

# Budgets
resource "aws_dynamodb_table" "budgets" {
  name         = "${var.resource_prefix}budgets"
  billing_mode = "PAY_PER_REQUEST"

  hash_key = "entity_id"

  attribute {
    name = "entity_id"
    type = "S"
  }

  tags = {
    Name = "${var.resource_prefix}budgets"
  }
}