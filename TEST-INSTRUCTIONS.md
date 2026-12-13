# Bedrock Quota Enforcement Testing Guide

## Overview
This guide walks you through testing the Bedrock quota enforcement system with a low budget to quickly trigger blocking.

---

## Prerequisites

1. **Terraform deployed** with test configuration
2. **AWS credentials** configured for the IAM user
3. **Python 3.8+** with boto3 installed
4. **SNS email subscription** confirmed

---

## Step 1: Deploy Test Configuration

### 1.1 Use Test Variables
```bash
cd Aflac-nelson/BedrockClaude

# Edit terraform.tfvars and set:
# user_monthly_token_budget = 10000
```

### 1.2 Deploy Infrastructure
```bash
terraform init
terraform plan
terraform apply
```

### 1.3 Get Access Keys
```bash
# Get the access key and secret
terraform output -raw iam_access_key_id
terraform output -raw iam_secret_access_key
```

### 1.4 Configure AWS Profile
Create `~/.aws/credentials`:
```ini
[aflac-terraform]
aws_access_key_id = YOUR_ACCESS_KEY
aws_secret_access_key = YOUR_SECRET_KEY
region = us-east-1
```

---

## Step 2: Verify Budget Initialization

```bash
# Check budget in DynamoDB
aws dynamodb get-item \
  --table-name aflac-budgets \
  --key '{"entity_id":{"S":"aflac-bedrock-claude-nelson-terraform-test"}}' \
  --profile default

# Should show budget: 10000
```

---

## Step 3: Monitor Setup

### Open Multiple Terminal Windows/Tabs:

#### Terminal 1: CloudWatch Logs (Bedrock Invocations)
```bash
aws logs tail aflac-bedrock-claude-terraform-test \
  --follow \
  --format short \
  --profile default
```

#### Terminal 2: Usage Processor Lambda Logs
```bash
aws logs tail /aws/lambda/aflac-usage-processor \
  --follow \
  --format short \
  --profile default
```

#### Terminal 3: Quota Enforcer Lambda Logs
```bash
aws logs tail /aws/lambda/aflac-quota-enforcer \
  --follow \
  --format short \
  --profile default
```

#### Terminal 4: CloudWatch Metrics
```bash
# Watch the metric in real-time
aws cloudwatch get-metric-statistics \
  --namespace BedrockQuota \
  --metric-name UserPercentUsed \
  --dimensions Name=User,Value=aflac-bedrock-claude-nelson-terraform-test \
  --start-time $(date -u -d '10 minutes ago' +%Y-%m-%dT%H:%M:%S) \
  --end-time $(date -u +%Y-%m-%dT%H:%M:%S) \
  --period 60 \
  --statistics Maximum \
  --profile default
```

---

## Step 4: Run Quota Test

### 4.1 Install Dependencies
```bash
pip install boto3
```

### 4.2 Run Test Script
The `test-scripts/` helpers have been removed. Send Bedrock requests as the test user with the AWS CLI or SDK until the quota is exceeded, then confirm the deny policy is applied in the next section.

### Expected Output:
```
======================================================================
BEDROCK QUOTA TEST - Triggering Enforcement
======================================================================
Model: anthropic.claude-sonnet-4-20250514
Profile: aflac-terraform
Region: us-east-1
Budget: 10,000 tokens (from terraform.tfvars)
======================================================================

[Request 1] Invoking model at 14:23:45...
✓ Success! Input: 15 tokens, Output: 150 tokens
  Response preview: AWS Bedrock is a fully managed service...
  Running total: 165 tokens
  Waiting 5 seconds...

[Request 2] Invoking model at 14:23:51...
✓ Success! Input: 15 tokens, Output: 148 tokens
  Running total: 328 tokens
...

⚠ Approaching budget limit (10,000 tokens)...
  Next request should trigger enforcement...

⏳ Waiting 30 seconds for log processing and alarm evaluation...

[Request 15] Invoking model at 14:28:12...
✗ Error: AccessDeniedException

🚫 USER BLOCKED! Quota enforcement is working!

======================================================================
QUOTA ENFORCEMENT TRIGGERED!
======================================================================
Total tokens used before block: 10,023
Total requests made: 15
```

---

## Step 5: Verify Enforcement

### 5.1 Check DynamoDB Ledger
```bash
aws dynamodb query \
  --table-name aflac-usage-ledger \
  --key-condition-expression "entity_id = :user" \
  --expression-attribute-values '{":user":{"S":"aflac-bedrock-claude-nelson-terraform-test"}}' \
  --profile default
```

Should show:
- `blocked: true`
- `total_tokens: >10000`
- `blocked_at: <timestamp>`

### 5.2 Check IAM Policy (Deny Applied)
```bash
aws iam get-user-policy \
  --user-name aflac-bedrock-claude-nelson-terraform-test \
  --policy-name aflac-bedrock-quota-exceeded \
  --profile default
```

Should return the Deny policy on bedrock:InvokeModel

### 5.3 Check CloudWatch Alarm State
```bash
aws cloudwatch describe-alarms \
  --alarm-names aflac-quota-100 \
  --profile default
```

Should show `StateValue: ALARM`

### 5.4 Check SNS Email
You should receive an email:
```
Subject: Bedrock Quota Exceeded - aflac-bedrock-claude-nelson-terraform-test

User: aflac-bedrock-claude-nelson-terraform-test

Quota exceeded.

Used Tokens: 10,023
Allowed Tokens: 10,000

AWS Bedrock access has been blocked.
```

---

## Step 6: Test Blocking

Try to make another Bedrock call:
```python
import boto3
import json

session = boto3.Session(profile_name="aflac-terraform")
bedrock = session.client("bedrock-runtime", region_name="us-east-1")

try:
    response = bedrock.invoke_model(
        modelId="anthropic.claude-sonnet-4-20250514",
        body=json.dumps({
            "anthropic_version": "bedrock-2023-05-31",
            "max_tokens": 100,
            "messages": [{"role": "user", "content": "Hello"}]
        })
    )
    print("❌ Should have been blocked!")
except Exception as e:
    print(f"✅ Correctly blocked: {e}")
```

---

## Step 7: Manual Restore (For Testing)

To restore access without waiting for monthly reset, run these commands:
```bash
# Remove deny policy
aws iam delete-user-policy \
  --user-name aflac-bedrock-claude-nelson-terraform-test \
  --policy-name aflac-bedrock-quota-exceeded \
  --profile default

# Update ledger
aws dynamodb update-item \
  --table-name aflac-usage-ledger \
  --key '{"entity_id":{"S":"aflac-bedrock-claude-nelson-terraform-test"},"period":{"S":"2026-12"}}' \
  --update-expression "SET blocked = :false, restored_at = :timestamp, restore_reason = :reason" \
  --expression-attribute-values '{":false":{"BOOL":false},":timestamp":{"S":"2026-12-10T12:00:00Z"},":reason":{"S":"ManualTestRestore"}}' \
  --profile default
```

---

## Monitoring Dashboard

View the CloudWatch Dashboard:
```bash
terraform output dashboard_url
```

Or go to: 
https://console.aws.amazon.com/cloudwatch/home?region=us-east-1#dashboards:name=bedrock-claude-invocation-metrics-terraform-test

---

## Troubleshooting

### Issue: User not blocked after exceeding quota

**Check:**
1. Budget exists in DynamoDB budgets table
2. CloudWatch subscription filter is active
3. Usage processor Lambda has no errors
4. CloudWatch alarm reached ALARM state
5. EventBridge rule triggered enforcer Lambda

### Issue: Lambda errors

**Check logs:**
```bash
# Processor errors
aws logs filter-log-events \
  --log-group-name /aws/lambda/aflac-usage-processor \
  --filter-pattern ERROR \
  --profile default

# Enforcer errors  
aws logs filter-log-events \
  --log-group-name /aws/lambda/aflac-quota-enforcer \
  --filter-pattern ERROR \
  --profile default
```

### Issue: Metrics not appearing

Wait 2-5 minutes for:
- Bedrock logs to arrive in CloudWatch
- Subscription filter to trigger Lambda
- Lambda to process and publish metrics
- Alarms to evaluate

---

## End-to-End Latency Measurement

Track timestamps from:
1. **Bedrock call** (`@timestamp` in bedrock logs)
2. **Processor execution** (Lambda start time)
3. **Metric published** (CloudWatch metric timestamp)
4. **Alarm triggers** (Alarm state change time)
5. **Enforcer blocks** (IAM policy creation timestamp)

Expected: **1-5 minutes total**

---

## Cleanup

After testing, to restore production budget:

1. Edit `terraform.tfvars`:
   ```hcl
   user_monthly_token_budget = 1000000  # 1M tokens
   ```

2. Apply changes:
   ```bash
   terraform apply
   ```

3. Manually update existing ledger entry if needed.
