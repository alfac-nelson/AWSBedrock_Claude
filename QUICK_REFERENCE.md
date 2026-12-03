# Quick Reference - Terraform vs Existing Resources

## Resource Names

| Resource | Existing (Manual) | Terraform (IaC) |
|----------|-------------------|-----------------|
| IAM User | `aflac-bedrock-claude-nelson` | `aflac-bedrock-claude-nelson-terraform` |
| Lambda | `aflac-quota-enforcer` | `aflac-quota-enforcer-terraform` |
| Log Group | `aflac-bedrock-claude` | `aflac-bedrock-claude-terraform` |
| SNS Topic | `aflac-bedrock-quota-alerts` | `aflac-bedrock-quota-alerts-terraform` |
| Dashboard | `bedrock-claude-invocation-metrics` | `bedrock-claude-invocation-metrics-terraform` |
| Subscription Filter | `aflac-token-quota-monitor` | `aflac-token-quota-monitor-terraform` |

## AWS Profiles

### Existing Profile
```ini
# ~/.aws/credentials
[aflac]
aws_access_key_id = AKIA... (existing)
aws_secret_access_key = ... (existing)
```

### Terraform Profile
```ini
# ~/.aws/credentials
[aflac-terraform]
aws_access_key_id = <from terraform output>
aws_secret_access_key = <from terraform output>
```

## VS Code Configuration

### Use Existing Resources
```bash
claude config bedrock --region us-east-1 --profile aflac
```

### Use Terraform Resources
```bash
claude config bedrock --region us-east-1 --profile aflac-terraform
```

## Common Commands

### Get Terraform Credentials
```bash
terraform output -raw iam_access_key_id
terraform output -raw iam_secret_access_key
```

### Check Which Profile VS Code is Using
```bash
cat ~/.claude/settings.json | grep -A2 bedrock
```

### Check Token Usage (Existing)
```bash
aws logs insights query \
  --log-group-name aflac-bedrock-claude \
  --start-time $(date -d '24 hours ago' +%s) \
  --end-time $(date +%s) \
  --query-string 'stats sum(input.inputTokenCount + output.outputTokenCount) as Total' \
  --profile aflac
```

### Check Token Usage (Terraform)
```bash
aws logs insights query \
  --log-group-name aflac-bedrock-claude-terraform \
  --start-time $(date -d '24 hours ago' +%s) \
  --end-time $(date +%s) \
  --query-string 'stats sum(input.inputTokenCount + output.outputTokenCount) as Total' \
  --profile aflac
```

### Reset Quota (Existing)
```bash
aws iam delete-user-policy \
  --user-name aflac-bedrock-claude-nelson \
  --policy-name aflac-bedrock-quota-exceeded \
  --profile aflac
```

### Reset Quota (Terraform)
```bash
aws iam delete-user-policy \
  --user-name aflac-bedrock-claude-nelson-terraform \
  --policy-name aflac-bedrock-quota-exceeded \
  --profile aflac
```

### View Dashboard (Existing)
```
https://console.aws.amazon.com/cloudwatch/home?region=us-east-1#dashboards:name=bedrock-claude-invocation-metrics
```

### View Dashboard (Terraform)
```bash
terraform output dashboard_url
# Or:
# https://console.aws.amazon.com/cloudwatch/home?region=us-east-1#dashboards:name=bedrock-claude-invocation-metrics-terraform
```

### View Lambda Logs (Existing)
```bash
aws logs tail /aws/lambda/aflac-quota-enforcer --follow --profile aflac
```

### View Lambda Logs (Terraform)
```bash
aws logs tail /aws/lambda/aflac-quota-enforcer-terraform --follow --profile aflac
```

### Check User Policies (Existing)
```bash
aws iam list-user-policies --user-name aflac-bedrock-claude-nelson --profile aflac
```

### Check User Policies (Terraform)
```bash
aws iam list-user-policies --user-name aflac-bedrock-claude-nelson-terraform --profile aflac
```

## Terraform Commands

### Deploy
```bash
terraform init
terraform plan
terraform apply
```

### Update Quota
```bash
# Edit terraform.tfvars
# Change ALLOWED_TOKENS in the Lambda console (no terraform apply needed)
```

### Destroy (Terraform resources only)
```bash
terraform destroy
# ✅ Deletes: *-terraform resources
# ❌ Keeps: Existing resources unchanged
```

### View Current Configuration
```bash
terraform show
```

### List All Outputs
```bash
terraform output
```

## Bedrock Logging Configuration

### For Existing Setup
- Log group: `aflac-bedrock-claude`
- Already configured

### For Terraform Setup (NEW)
- Log group: `aflac-bedrock-claude-terraform`
- Need to configure in Bedrock console

**You can have BOTH logging configurations active!**

## Which Environment Am I Using?

### Check VS Code Settings
```bash
cat ~/.claude/settings.json | grep -A3 bedrock
```

**Output Example:**
```json
"bedrock": {
  "region": "us-east-1",
  "profile": "aflac"              ← Shows which profile
}
```

- `"profile": "aflac"` = Using existing resources
- `"profile": "aflac-terraform"` = Using Terraform resources

### Check Current IAM User
```bash
# See which credentials are active
aws sts get-caller-identity --profile aflac
aws sts get-caller-identity --profile aflac-terraform
```

## Tags

All Terraform resources are tagged:
```json
{
  "Project": "Pace-Aflac-POC",
  "ManagedBy": "Terraform",
  "Environment": "production"
}
```

### List Terraform Resources by Tag
```bash
aws resourcegroupstaggingapi get-resources \
  --tag-filters Key=ManagedBy,Values=Terraform Key=Project,Values=Pace-Aflac-POC \
  --region us-east-1 \
  --profile aflac
```

## Switching Workflow

### From Existing to Terraform
1. `terraform apply` (create Terraform resources)
2. `terraform output -raw iam_access_key_id` (get new keys)
3. Add `[aflac-terraform]` to `~/.aws/credentials`
4. `claude config bedrock --region us-east-1 --profile aflac-terraform`
5. Configure Bedrock logging to `aflac-bedrock-claude-terraform`
6. Test with VS Code

### From Terraform to Existing
1. `claude config bedrock --region us-east-1 --profile aflac`
2. Continue using existing resources

## Troubleshooting

### Both Environments Side-by-Side
```bash
# Terminal 1: Monitor existing Lambda
aws logs tail /aws/lambda/aflac-quota-enforcer --follow --profile aflac

# Terminal 2: Monitor Terraform Lambda
aws logs tail /aws/lambda/aflac-quota-enforcer-terraform --follow --profile aflac

# Terminal 3: Use VS Code Claude Code
# See which Lambda triggers
```

### Compare Configurations
```bash
# Existing
aws lambda get-function-configuration --function-name aflac-quota-enforcer --profile aflac

# Terraform
aws lambda get-function-configuration --function-name aflac-quota-enforcer-terraform --profile aflac
```

## Summary

✅ **Two complete, separate environments**  
✅ **Switch by changing AWS profile in VS Code**  
✅ **Existing = `aflac` profile (manual)**  
✅ **Terraform = `aflac-terraform` profile (IaC)**  
✅ **terraform destroy is SAFE** (only removes Terraform resources)  
✅ **All Terraform resources tagged** (`Project: Pace-Aflac-POC`)
