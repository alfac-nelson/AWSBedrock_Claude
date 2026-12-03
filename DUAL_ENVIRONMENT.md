# Dual Environment Setup - Existing vs Terraform

This Terraform configuration creates **NEW resources** with `-terraform` suffix. Your existing resources remain untouched for troubleshooting.

## Two Separate Environments

### Environment 1: Existing (Manual)
**For troubleshooting and testing**

| Resource | Name |
|----------|------|
| IAM User | `aflac-bedrock-claude-nelson` |
| Lambda | `aflac-quota-enforcer` |
| Log Group | `aflac-bedrock-claude` |
| SNS Topic | `aflac-bedrock-quota-alerts` |
| Dashboard | `bedrock-claude-invocation-metrics` |
| **Status** | ✅ Already exists, managed manually |

### Environment 2: Terraform (IaC)
**For production, managed by Terraform**

| Resource | Name |
|----------|------|
| IAM User | `aflac-bedrock-claude-nelson-terraform` |
| Lambda | `aflac-quota-enforcer-terraform` |
| Log Group | `aflac-bedrock-claude-terraform` |
| SNS Topic | `aflac-bedrock-quota-alerts-terraform` |
| Dashboard | `bedrock-claude-invocation-metrics-terraform` |
| **Status** | ⚙️  Created by Terraform |

---

## Why Two Environments?

1. **Safety**: `terraform destroy` only removes Terraform-managed resources
2. **Troubleshooting**: Keep existing setup for comparison
3. **Testing**: Test Terraform changes without affecting manual setup
4. **Flexibility**: Switch between environments easily

---

## Switching Between Environments

### Option A: Use Existing Resources (Manual Setup)

**AWS Credentials:**
```ini
# ~/.aws/credentials
[aflac]
aws_access_key_id = AKIA... (existing key)
aws_secret_access_key = ... (existing secret)
```

**VS Code Configuration:**
```bash
claude config bedrock --region us-east-1 --profile aflac
```

**What You Get:**
- Uses existing IAM user
- Logs to existing CloudWatch log group
- Monitored by existing Lambda
- Existing SNS notifications
- Existing dashboard

---

### Option B: Use Terraform Resources (IaC-Managed)

**AWS Credentials:**
```bash
# Get Terraform-created credentials
terraform output -raw iam_access_key_id
terraform output -raw iam_secret_access_key
```

Add to `~/.aws/credentials`:
```ini
[aflac-terraform]
aws_access_key_id = <terraform_key_id>
aws_secret_access_key = <terraform_secret>
```

**VS Code Configuration:**
```bash
claude config bedrock --region us-east-1 --profile aflac-terraform
```

**What You Get:**
- Uses Terraform-created IAM user
- Logs to Terraform CloudWatch log group
- Monitored by Terraform Lambda
- Terraform SNS notifications
- Terraform dashboard

---

## Quick Switch Commands

### Switch to Existing (Manual)
```bash
# Update VS Code Claude config
claude config bedrock --region us-east-1 --profile aflac

# Or manually edit ~/.claude/settings.json
{
  "bedrock": {
    "region": "us-east-1",
    "profile": "aflac"
  }
}
```

### Switch to Terraform
```bash
# Update VS Code Claude config
claude config bedrock --region us-east-1 --profile aflac-terraform

# Or manually edit ~/.claude/settings.json
{
  "bedrock": {
    "region": "us-east-1",
    "profile": "aflac-terraform"
  }
}
```

---

## Comparison Table

| Feature | Existing (Manual) | Terraform (IaC) |
|---------|-------------------|-----------------|
| **IAM User** | aflac-bedrock-claude-nelson | aflac-bedrock-claude-nelson-terraform |
| **AWS Profile** | `aflac` | `aflac-terraform` |
| **CloudWatch Logs** | aflac-bedrock-claude | aflac-bedrock-claude-terraform |
| **Lambda Function** | aflac-quota-enforcer | aflac-quota-enforcer-terraform |
| **SNS Topic** | aflac-bedrock-quota-alerts | aflac-bedrock-quota-alerts-terraform |
| **Dashboard** | bedrock-claude-invocation-metrics | bedrock-claude-invocation-metrics-terraform |
| **Quota** | 8500 tokens | 8500 tokens (configurable) |
| **Email** | 316531@ust.com | 316531@ust.com |
| **Managed By** | Manual | Terraform |
| **Can Destroy** | ❌ No (manual resources) | ✅ Yes (`terraform destroy`) |

---

## Deployment Workflow

### 1. Keep Existing Resources
```bash
# Your existing resources remain untouched
aws iam get-user --user-name aflac-bedrock-claude-nelson --profile aflac
# ✅ Still exists
```

### 2. Deploy Terraform Resources
```bash
cd C:\my\bedrock_claude\Terraform
terraform apply
# Creates NEW resources with -terraform suffix
```

### 3. Test Terraform Setup
```bash
# Switch to Terraform environment
claude config bedrock --region us-east-1 --profile aflac-terraform

# Use VS Code Claude Code
# Monitor Terraform dashboard
```

### 4. If Issues, Revert to Existing
```bash
# Switch back to existing environment
claude config bedrock --region us-east-1 --profile aflac

# Your existing setup still works!
```

### 5. When Ready, Use Terraform Exclusively
```bash
# Keep using Terraform resources
# Keep existing for troubleshooting only
```

---

## Terraform Destroy Safety

### What Gets Deleted
```bash
terraform destroy
```

**Deleted (Terraform-managed only):**
- ✅ aflac-bedrock-claude-nelson-terraform
- ✅ aflac-quota-enforcer-terraform
- ✅ aflac-bedrock-claude-terraform
- ✅ aflac-bedrock-quota-alerts-terraform
- ✅ bedrock-claude-invocation-metrics-terraform

**NOT Deleted (existing resources):**
- ❌ aflac-bedrock-claude-nelson
- ❌ aflac-quota-enforcer
- ❌ aflac-bedrock-claude
- ❌ aflac-bedrock-quota-alerts
- ❌ bedrock-claude-invocation-metrics

---

## Troubleshooting with Dual Environment

### Compare Configurations
```bash
# Check existing Lambda env vars
aws lambda get-function-configuration \
  --function-name aflac-quota-enforcer \
  --profile aflac

# Check Terraform Lambda env vars
aws lambda get-function-configuration \
  --function-name aflac-quota-enforcer-terraform \
  --profile aflac
```

### Compare Token Usage
```bash
# Existing log group
aws logs insights query \
  --log-group-name aflac-bedrock-claude \
  --query-string 'stats sum(input.inputTokenCount + output.outputTokenCount)'

# Terraform log group
aws logs insights query \
  --log-group-name aflac-bedrock-claude-terraform \
  --query-string 'stats sum(input.inputTokenCount + output.outputTokenCount)'
```

### Test Both Dashboards
- Existing: https://console.aws.amazon.com/cloudwatch/home?region=us-east-1#dashboards:name=bedrock-claude-invocation-metrics
- Terraform: https://console.aws.amazon.com/cloudwatch/home?region=us-east-1#dashboards:name=bedrock-claude-invocation-metrics-terraform

---

## Best Practices

### For Testing
1. Deploy Terraform resources
2. Test with Terraform environment
3. Compare with existing environment
4. Identify any differences

### For Production
1. Fully test Terraform setup
2. Update documentation to use `aflac-terraform` profile
3. Keep existing as backup
4. Monitor both initially

### For Cleanup
1. When confident, decommission existing resources manually
2. Update all documentation to remove references to manual setup
3. Use Terraform exclusively going forward

---

## Resource Tags

All Terraform resources are tagged:
```json
{
  "Project": "Pace-Aflac-POC",
  "ManagedBy": "Terraform",
  "Environment": "production"
}
```

Filter by tag to see only Terraform resources:
```bash
aws resourcegroupstaggingapi get-resources \
  --tag-filters Key=ManagedBy,Values=Terraform \
  --profile aflac
```

---

## Summary

✅ **Terraform creates NEW resources** (-terraform suffix)  
✅ **Existing resources untouched** (for troubleshooting)  
✅ **Switch between environments** (change AWS profile)  
✅ **Safe terraform destroy** (only removes Terraform resources)  
✅ **All Terraform resources tagged** (Pace-Aflac-POC)  

**Current Active Environment:** Check `~/.claude/settings.json` → `bedrock.profile` value
- `aflac` = Using existing resources
- `aflac-terraform` = Using Terraform resources
