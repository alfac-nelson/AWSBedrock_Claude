# Multi-User Bedrock Quota Enforcement Setup

This guide shows how to configure the system for **multiple users** (e.g., 4 users) with independent quota tracking and enforcement.

---

## 🏗️ **Architecture for Multiple Users**

### **Key Design Principles**

✅ **Independent Tracking** - Each user has separate usage counters  
✅ **Individual Budgets** - Different token limits per user  
✅ **Isolated Enforcement** - Blocking User A doesn't affect User B  
✅ **Shared Infrastructure** - Same Lambda functions, single log group  
✅ **Per-User Metrics** - CloudWatch metrics with User dimension  

---

## 📊 **Data Structure with 4 Users**

### **DynamoDB: `aflac-budgets` Table**

```json
[
  {
    "entity_id": "user-alice",
    "budget": 1000000,
    "type": "user",
    "created_at": "2026-12-10T09:00:06Z"
  },
  {
    "entity_id": "user-bob",
    "budget": 500000,
    "type": "user",
    "created_at": "2026-12-10T09:00:06Z"
  },
  {
    "entity_id": "user-charlie",
    "budget": 2000000,
    "type": "user",
    "created_at": "2026-12-10T09:00:06Z"
  },
  {
    "entity_id": "user-diana",
    "budget": 1000000,
    "type": "user",
    "created_at": "2026-12-10T09:00:06Z"
  }
]
```

**Different budgets per user!**

---

### **DynamoDB: `aflac-usage-ledger` Table**

```json
[
  {
    "entity_id": "user-alice",
    "period": "2026-12",
    "total_tokens": 450000,
    "input_tokens": 50000,
    "output_tokens": 400000,
    "budget": 1000000,
    "blocked": false
  },
  {
    "entity_id": "user-bob",
    "period": "2026-12",
    "total_tokens": 520000,
    "input_tokens": 60000,
    "output_tokens": 460000,
    "budget": 500000,
    "blocked": true,
    "blocked_at": "2026-12-15T10:30:00Z",
    "block_reason": "QuotaExceeded"
  },
  {
    "entity_id": "user-charlie",
    "period": "2026-12",
    "total_tokens": 1200000,
    "input_tokens": 150000,
    "output_tokens": 1050000,
    "budget": 2000000,
    "blocked": false
  },
  {
    "entity_id": "user-diana",
    "period": "2026-12",
    "total_tokens": 25000,
    "input_tokens": 3000,
    "output_tokens": 22000,
    "budget": 1000000,
    "blocked": false
  }
]
```

**Key Points:**
- Each user has own row (PK: `entity_id`, SK: `period`)
- **User Bob is blocked** (104% usage)
- Other users continue working normally
- Same month `period` for all users

---

### **CloudWatch Metrics: `BedrockQuota/UserPercentUsed`**

```
Namespace: BedrockQuota
Metric: UserPercentUsed

Datapoints:
  - Dimensions: {User: "user-alice"}    → Value: 45.0%
  - Dimensions: {User: "user-bob"}      → Value: 104.0% (ALARM!)
  - Dimensions: {User: "user-charlie"}  → Value: 60.0%
  - Dimensions: {User: "user-diana"}    → Value: 2.5%
```

**Each user has independent metric stream!**

---

### **CloudWatch Alarms (12 Total = 3 per User)**

| User | 70% Alarm | 90% Alarm | 100% Alarm | Current State |
|------|-----------|-----------|------------|---------------|
| Alice | aflac-quota-70-alice | aflac-quota-90-alice | aflac-quota-100-alice | ✅ OK |
| Bob | aflac-quota-70-bob | aflac-quota-90-bob | aflac-quota-100-bob | 🔴 ALARM |
| Charlie | aflac-quota-70-charlie | aflac-quota-90-charlie | aflac-quota-100-charlie | ✅ OK |
| Diana | aflac-quota-70-diana | aflac-quota-90-diana | aflac-quota-100-diana | ✅ OK |

**Bob's 100% alarm triggered → Enforcer blocked only Bob**

---

## 🔄 **Multi-User Flow Example**

### **Scenario: All 4 Users Call Bedrock Simultaneously**

#### **T=0: All Users Make Bedrock Calls**

```
Alice   → Bedrock API → "Explain AWS"     → 150 tokens
Bob     → Bedrock API → "Write a story"   → 500 tokens
Charlie → Bedrock API → "Debug this code" → 2000 tokens
Diana   → Bedrock API → "Quick question"  → 50 tokens
```

---

#### **T=5s: CloudWatch Receives 4 Log Entries**

```
CloudWatch Log Group: aflac-bedrock-claude-terraform-test

Log Entry 1:
{
  "identity": {"arn": "arn:aws:iam::123:user/user-alice"},
  "input": {"inputTokenCount": 15},
  "output": {"outputTokenCount": 135}
}

Log Entry 2:
{
  "identity": {"arn": "arn:aws:iam::123:user/user-bob"},
  "input": {"inputTokenCount": 50},
  "output": {"outputTokenCount": 450}
}

Log Entry 3:
{
  "identity": {"arn": "arn:aws:iam::123:user/user-charlie"},
  "input": {"inputTokenCount": 200},
  "output": {"outputTokenCount": 1800}
}

Log Entry 4:
{
  "identity": {"arn": "arn:aws:iam::123:user/user-diana"},
  "input": {"inputTokenCount": 5},
  "output": {"outputTokenCount": 45}
}
```

**All in same log group, different ARNs!**

---

#### **T=6s: Subscription Filter Triggers Lambda (Batched)**

CloudWatch batches the 4 log entries and sends them to `usage-processor` Lambda in a single invocation:

```python
event = {
  "awslogs": {
    "data": "compressed_base64_encoded_data"
  }
}

# Lambda receives:
payload = {
  "logEvents": [
    {"id": "event1", "message": "{...alice...}"},
    {"id": "event2", "message": "{...bob...}"},
    {"id": "event3", "message": "{...charlie...}"},
    {"id": "event4", "message": "{...diana...}"}
  ]
}
```

---

#### **T=7s: Lambda Processes Each User Independently**

```python
for log_event in payload["logEvents"]:
    record_id = log_event["id"]
    
    # Deduplication
    if not acquire_record(record_id):
        continue  # Skip duplicates
    
    # Extract user and tokens
    message = json.loads(log_event["message"])
    user = message["identity"]["arn"].split("/")[-1]
    
    # Update THIS USER's ledger entry
    ledger.update_item(
        Key={"entity_id": user, "period": "2026-12"},
        UpdateExpression="ADD total_tokens :tokens",
        ExpressionAttributeValues={":tokens": total}
    )
    
    # Publish THIS USER's metric
    cloudwatch.put_metric_data(
        Namespace="BedrockQuota",
        MetricData=[{
            "MetricName": "UserPercentUsed",
            "Dimensions": [{"Name": "User", "Value": user}],
            "Value": percent_used
        }]
    )
```

**Result: 4 separate DynamoDB updates, 4 separate metric publications**

---

#### **T=8s: DynamoDB Ledger Updated**

```json
// Alice: 450,000 → 450,150 tokens (45.015%)
{
  "entity_id": "user-alice",
  "period": "2026-12",
  "total_tokens": 450150
}

// Bob: 519,500 → 520,000 tokens (104.0%) ⚠️ EXCEEDS!
{
  "entity_id": "user-bob",
  "period": "2026-12",
  "total_tokens": 520000
}

// Charlie: 1,198,000 → 1,200,000 tokens (60.0%)
{
  "entity_id": "user-charlie",
  "period": "2026-12",
  "total_tokens": 1200000
}

// Diana: 24,950 → 25,000 tokens (2.5%)
{
  "entity_id": "user-diana",
  "period": "2026-12",
  "total_tokens": 25000
}
```

---

#### **T=1-5 min: CloudWatch Evaluates Alarms**

```
Alice's alarms:   45.015% < 70%  → ✅ OK
Bob's alarms:     104.0% >= 100% → 🔴 ALARM (100% threshold)
Charlie's alarms: 60.0% < 70%    → ✅ OK
Diana's alarms:   2.5% < 70%     → ✅ OK
```

**Only Bob's alarm triggers!**

---

#### **T=1-5 min: EventBridge Triggers Enforcer**

```
EventBridge detects:
  Alarm: aflac-quota-100-bob
  State: OK → ALARM
  
Triggers: quota-enforcer Lambda
```

---

#### **T=1-5 min: Enforcer Blocks ONLY Bob**

```python
# Enforcer scans ledger
items = ledger.scan()

for item in items:
    user = item["entity_id"]
    used = item["total_tokens"]
    budget = item["budget"]
    
    if (used / budget) >= 1.0:  # 100%+
        # Apply IAM deny policy
        iam.put_user_policy(
            UserName=user,
            PolicyName="aflac-bedrock-quota-exceeded",
            PolicyDocument=DENY_POLICY
        )
        
        # Update ledger
        ledger.update_item(
            Key={"entity_id": user, "period": "2026-12"},
            UpdateExpression="SET blocked = :true, blocked_at = :now",
            ExpressionAttributeValues={
                ":true": True,
                ":now": "2026-12-15T10:30:00Z"
            }
        )
```

**Result:**
- ✅ Alice: Can still call Bedrock
- 🚫 Bob: IAM Deny policy applied → BLOCKED
- ✅ Charlie: Can still call Bedrock
- ✅ Diana: Can still call Bedrock

---

#### **T=1-5 min: Bob Gets Email**

```
To: bob@company.com
Subject: Bedrock Quota Exceeded - user-bob

User: user-bob
Quota exceeded.
Used Tokens: 520,000
Allowed Tokens: 500,000
AWS Bedrock access has been blocked.
```

**Other users receive no email (they're under quota)**

---

#### **T=Next Request: Bob Blocked, Others Continue**

```
Alice   → Bedrock API → ✅ SUCCESS (45% usage)
Bob     → Bedrock API → ❌ AccessDeniedException (blocked)
Charlie → Bedrock API → ✅ SUCCESS (60% usage)
Diana   → Bedrock API → ✅ SUCCESS (2.5% usage)
```

---

## 🛠️ **Terraform Configuration for 4 Users**

### **Option 1: Create 4 Separate IAM Users (Recommended)**

Create a new file: `users.tf`

```hcl
# Define users with their budgets
locals {
  users = {
    "user-alice" = {
      budget = 1000000  # 1M tokens
      email  = "alice@company.com"
    }
    "user-bob" = {
      budget = 500000   # 500K tokens
      email  = "bob@company.com"
    }
    "user-charlie" = {
      budget = 2000000  # 2M tokens
      email  = "charlie@company.com"
    }
    "user-diana" = {
      budget = 1000000  # 1M tokens
      email  = "diana@company.com"
    }
  }
}

# Create IAM users
resource "aws_iam_user" "bedrock_users" {
  for_each = local.users
  name     = each.key

  tags = {
    Project   = var.project_tag
    ManagedBy = "Terraform"
  }
}

# Create access keys
resource "aws_iam_access_key" "bedrock_users" {
  for_each = aws_iam_user.bedrock_users
  user     = each.value.name
}

# Attach Bedrock invoke policy to all users
resource "aws_iam_user_policy" "bedrock_invoke" {
  for_each = aws_iam_user.bedrock_users
  name     = "bedrock-invoke"
  user     = each.value.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "bedrock:InvokeModel",
        "bedrock:InvokeModelWithResponseStream"
      ]
      Resource = "arn:aws:bedrock:${var.aws_region}::foundation-model/anthropic.claude-*"
    }]
  })
}

# Initialize budgets for all users
resource "aws_dynamodb_table_item" "user_budgets" {
  for_each   = local.users
  table_name = aws_dynamodb_table.budgets.name
  hash_key   = aws_dynamodb_table.budgets.hash_key

  item = jsonencode({
    entity_id = {S = each.key}
    budget    = {N = tostring(each.value.budget)}
    type      = {S = "user"}
    created_at = {S = timestamp()}
  })

  lifecycle {
    ignore_changes = [item]
  }
}

# Create CloudWatch alarms for each user (70%, 90%, 100%)
resource "aws_cloudwatch_metric_alarm" "usage_70" {
  for_each = local.users

  alarm_name          = "${var.resource_prefix}quota-70-${each.key}"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "UserPercentUsed"
  namespace           = "BedrockQuota"
  period              = 300
  statistic           = "Maximum"
  threshold           = 70

  dimensions = {
    User = each.key
  }

  alarm_actions = [aws_sns_topic.quota_alerts.arn]
}

resource "aws_cloudwatch_metric_alarm" "usage_90" {
  for_each = local.users

  alarm_name          = "${var.resource_prefix}quota-90-${each.key}"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "UserPercentUsed"
  namespace           = "BedrockQuota"
  period              = 300
  statistic           = "Maximum"
  threshold           = 90

  dimensions = {
    User = each.key
  }

  alarm_actions = [aws_sns_topic.quota_alerts.arn]
}

resource "aws_cloudwatch_metric_alarm" "usage_100" {
  for_each = local.users

  alarm_name          = "${var.resource_prefix}quota-100-${each.key}"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "UserPercentUsed"
  namespace           = "BedrockQuota"
  period              = 300
  statistic           = "Maximum"
  threshold           = 100

  dimensions = {
    User = each.key
  }

  alarm_actions = [aws_sns_topic.quota_alerts.arn]
}
```

---

### **Option 2: Use Existing IAM Users (If Already Created)**

If your users already exist, just initialize their budgets:

```hcl
# Reference existing users
data "aws_iam_user" "existing_users" {
  for_each  = toset([
    "user-alice",
    "user-bob",
    "user-charlie",
    "user-diana"
  ])
  user_name = each.key
}

# Initialize budgets for existing users
resource "aws_dynamodb_table_item" "user_budgets" {
  for_each   = {
    "user-alice"   = 1000000
    "user-bob"     = 500000
    "user-charlie" = 2000000
    "user-diana"   = 1000000
  }

  table_name = aws_dynamodb_table.budgets.name
  hash_key   = "entity_id"

  item = jsonencode({
    entity_id  = {S = each.key}
    budget     = {N = tostring(each.value)}
    type       = {S = "user"}
    created_at = {S = timestamp()}
  })
}
```

---

## 📧 **SNS Email Configuration for Multiple Users**

### **Option A: One Topic, Multiple Subscriptions**

```hcl
# One SNS topic
resource "aws_sns_topic" "quota_alerts" {
  name = "aflac-bedrock-quota-alerts"
}

# Subscribe all user emails
resource "aws_sns_topic_subscription" "user_emails" {
  for_each  = local.users
  topic_arn = aws_sns_topic.quota_alerts.arn
  protocol  = "email"
  endpoint  = each.value.email
}
```

**Result:** All users get all quota alerts (Alice gets notified when Bob is blocked)

---

### **Option B: Per-User SNS Topics** (More Targeted)

```hcl
# One SNS topic per user
resource "aws_sns_topic" "user_quota_alerts" {
  for_each = local.users
  name     = "quota-alerts-${each.key}"
}

resource "aws_sns_topic_subscription" "user_emails" {
  for_each  = local.users
  topic_arn = aws_sns_topic.user_quota_alerts[each.key].arn
  protocol  = "email"
  endpoint  = each.value.email
}

# Update alarms to use per-user topics
resource "aws_cloudwatch_metric_alarm" "usage_100" {
  for_each = local.users
  # ... alarm config ...
  alarm_actions = [aws_sns_topic.user_quota_alerts[each.key].arn]
}
```

**Result:** Each user only gets their own quota alerts

---

## 🔍 **Monitoring Multiple Users**

### **CloudWatch Dashboard with All Users**

Update `cloudwatch.tf`:

```hcl
resource "aws_cloudwatch_dashboard" "bedrock_metrics" {
  dashboard_name = var.dashboard_name

  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "log"
        x      = 0
        y      = 0
        width  = 24
        height = 6
        properties = {
          query   = <<-EOT
            SOURCE "${var.log_group_name}"
            | fields @timestamp, identity.arn as User, 
                    input.inputTokenCount as InputTokens, 
                    output.outputTokenCount as OutputTokens
            | filter schemaType = "ModelInvocationLog"
            | stats 
                count(*) as Invocations,
                sum(InputTokens) as TotalInput,
                sum(OutputTokens) as TotalOutput,
                sum(InputTokens + OutputTokens) as TotalTokens
              by User
          EOT
          region  = var.aws_region
          view    = "table"
          title   = "Token Usage by User"
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 6
        width  = 12
        height = 6
        properties = {
          metrics = [
            ["BedrockQuota", "UserPercentUsed", {"stat": "Maximum", "label": "Alice"}],
            ["...", {"stat": "Maximum", "label": "Bob"}],
            ["...", {"stat": "Maximum", "label": "Charlie"}],
            ["...", {"stat": "Maximum", "label": "Diana"}]
          ]
          view    = "timeSeries"
          region  = var.aws_region
          title   = "Quota Usage % by User"
          yAxis   = {
            left = {
              min = 0
              max = 120
            }
          }
        }
      }
    ]
  })
}
```

---

## 🚀 **Deployment Steps for 4 Users**

### **1. Update Configuration**

Edit `terraform.tfvars`:

```hcl
# Users and their budgets
users = {
  "user-alice" = {
    budget = 1000000
    email  = "alice@company.com"
  }
  "user-bob" = {
    budget = 500000
    email  = "bob@company.com"
  }
  "user-charlie" = {
    budget = 2000000
    email  = "charlie@company.com"
  }
  "user-diana" = {
    budget = 1000000
    email  = "diana@company.com"
  }
}
```

---

### **2. Deploy Infrastructure**

```bash
terraform init
terraform plan  # Review: 4 users, 12 alarms, 4 budgets
terraform apply
```

**Creates:**
- 4 IAM users
- 4 access key pairs
- 4 budget entries
- 12 CloudWatch alarms (3 per user)
- 4 SNS email subscriptions

---

### **3. Distribute Credentials**

```bash
# Get Alice's credentials
terraform output -json | jq '.bedrock_users_access_keys.value["user-alice"]'

# Get all credentials
terraform output -json bedrock_users_access_keys
```

Each user gets:
- Access Key ID
- Secret Access Key

---

### **4. Each User Configures Their Profile**

**Alice's config (`~/.aws/credentials`):**
```ini
[alice-bedrock]
aws_access_key_id = AKIAXXXXXXALICE
aws_secret_access_key = secret_alice
region = us-east-1
```

**Bob's config:**
```ini
[bob-bedrock]
aws_access_key_id = AKIAXXXXXXBOB
aws_secret_access_key = secret_bob
region = us-east-1
```

(Same for Charlie and Diana)

---

### **5. Users Point Claude Code to Their Profiles**

**Alice:**
```bash
claude config bedrock --region us-east-1 --profile alice-bedrock
```

**Bob:**
```bash
claude config bedrock --region us-east-1 --profile bob-bedrock
```

---

## 📊 **Monitoring All Users**

### **View All User Usage**

```bash
# Query DynamoDB ledger
aws dynamodb scan \
  --table-name aflac-usage-ledger \
  --filter-expression "period = :period" \
  --expression-attribute-values '{":period":{"S":"2026-12"}}' \
  --profile aflac
```

**Output:**
```json
[
  {"entity_id": "user-alice", "total_tokens": 450000, "budget": 1000000, "blocked": false},
  {"entity_id": "user-bob", "total_tokens": 520000, "budget": 500000, "blocked": true},
  {"entity_id": "user-charlie", "total_tokens": 1200000, "budget": 2000000, "blocked": false},
  {"entity_id": "user-diana", "total_tokens": 25000, "budget": 1000000, "blocked": false}
]
```

---

### **Check Who's Blocked**

```bash
aws dynamodb scan \
  --table-name aflac-usage-ledger \
  --filter-expression "blocked = :true AND period = :period" \
  --expression-attribute-values '{":true":{"BOOL":true},":period":{"S":"2026-12"}}' \
  --profile aflac
```

**Result:** Only Bob's entry

---

### **View CloudWatch Metrics**

```bash
# Get all user metrics
aws cloudwatch list-metrics \
  --namespace BedrockQuota \
  --metric-name UserPercentUsed \
  --profile aflac
```

**Result:**
```
Dimensions:
  - User: user-alice
  - User: user-bob
  - User: user-charlie
  - User: user-diana
```

---

## 🔄 **Monthly Reset for All Users**

On **January 1st, 00:00 UTC**, the restorer Lambda:

1. **Scans ledger for ALL blocked users:**
   ```python
   blocked_users = ledger.scan(
       FilterExpression=Attr("blocked").eq(True)
   )
   # Returns: [{"entity_id": "user-bob", ...}]
   ```

2. **Removes IAM deny policies for blocked users:**
   ```python
   for user in blocked_users:
       iam.delete_user_policy(
           UserName="user-bob",
           PolicyName="aflac-bedrock-quota-exceeded"
       )
   ```

3. **Updates ledger:**
   ```python
   ledger.update_item(
       Key={"entity_id": "user-bob", "period": "2026-12"},
       UpdateExpression="SET blocked = :false, restored_at = :now"
   )
   ```

4. **Result:** Bob can call Bedrock again in January!

---

## 💰 **Cost Impact with 4 Users**

| Service | Single User | 4 Users | Notes |
|---------|-------------|---------|-------|
| Lambda Invocations | ~$0.20/mo | ~$0.20/mo | Same (batched processing) |
| CloudWatch Logs | ~$0.50/mo | ~$0.50/mo | Same log group |
| CloudWatch Alarms | $0.30/mo (3 alarms) | $1.20/mo (12 alarms) | +$0.90 |
| CloudWatch Dashboard | $3.00/mo | $3.00/mo | Same dashboard |
| DynamoDB | Negligible | Negligible | 4x rows, still tiny |
| **Total** | **~$4.00/mo** | **~$4.90/mo** | **+$0.90/mo** |

**Very minimal cost increase!**

---

## 🎯 **Summary**

### **What Changes with 4 Users:**
✅ 4 separate IAM users with individual credentials  
✅ 4 budget entries in DynamoDB  
✅ 4 independent usage tracking entries per month  
✅ 12 CloudWatch alarms (3 per user)  
✅ Independent enforcement (blocking one doesn't affect others)  

### **What Stays the Same:**
✅ Single log group (all users log to same place)  
✅ Same Lambda functions (process all users)  
✅ Same DynamoDB tables (just more rows)  
✅ Single monthly reset (restores all blocked users)  

### **Key Benefit:**
Each user is **completely isolated** - one user hitting their quota doesn't impact anyone else!

---

Would you like me to generate the actual Terraform configuration files for your 4 specific users?
