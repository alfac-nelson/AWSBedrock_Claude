# Bedrock Claude Quota Enforcement - Terraform Infrastructure

This Terraform configuration deploys a complete AWS infrastructure for enforcing token quotas on AWS Bedrock Claude usage.

## ⚠️ Important: Dual Environment Setup

This Terraform creates **NEW resources** with `-terraform` suffix. Your existing resources remain untouched.

**Two Environments:**
1. **Existing** (`aflac` profile) - Manual setup, for troubleshooting
2. **Terraform** (`aflac-terraform` profile) - IaC-managed, new resources

**See:** [DUAL_ENVIRONMENT.md](DUAL_ENVIRONMENT.md) for complete details on switching between environments.

**terraform destroy** only removes Terraform resources, NOT your existing ones! ✅

## Architecture

```
VS Code Claude → AWS Bedrock → CloudWatch Logs → Subscription Filter
                                     ↓                    ↓
                              (Invocation logs)     Lambda Function
                                                          ↓
                                                 ┌────────┴────────┐
                                                 ↓                 ↓
                                           Query Usage      Apply Deny Policy
                                                 ↓                 ↓
                                           Compare Quota    Block IAM User
                                                               ↓
                                                          Send SNS Email
```

## Resources Created (with -terraform suffix)

All Terraform-managed resources have `-terraform` suffix and are tagged with `Project: Pace-Aflac-POC`:

| Resource Type | Name |
|---------------|------|
| **IAM User** | `aflac-bedrock-claude-nelson-terraform` |
| **Lambda Function** | `aflac-quota-enforcer-terraform` |
| **IAM Role** | `aflac-quota-enforcer-terraform-role` |
| **CloudWatch Log Group** | `aflac-bedrock-claude-terraform` |
| **Subscription Filter** | `aflac-token-quota-monitor-terraform` |
| **SNS Topic** | `aflac-bedrock-quota-alerts-terraform` |
| **CloudWatch Dashboard** | `bedrock-claude-invocation-metrics-terraform` |

**Your existing resources are NOT managed by Terraform and remain untouched.**

## Prerequisites

1. **AWS CLI** configured with `aflac` profile
2. **Terraform** >= 1.0 installed
3. **AWS Bedrock** access enabled in your account
4. **Email address** for receiving quota alerts

## Quick Start

### 1. Clone and Navigate

```bash
cd C:\my\bedrock_claude\Terraform
```

### 2. Configure Variables

```bash
# Create terraform.tfvars with your settings (names and defaults are in variables.tf)
notepad terraform.tfvars
```

**Key variables to update:**
- `email_address` - Your email for notifications
- Token limit: set in the Lambda `ALLOWED_TOKENS` variable (initial value is 100 for the Terraform user; edit it in the console after deploy)

### 3. Initialize Terraform

```bash
terraform init
```

### 4. Review Plan

```bash
terraform plan
```

### 5. Deploy Infrastructure

```bash
terraform apply
```

Type `yes` when prompted.

### 6. Post-Deployment Steps

#### a. Confirm SNS Email Subscription

Check your email inbox for AWS SNS confirmation and click the link.

#### b. Get IAM Credentials

```bash
# Get access key ID
terraform output -raw iam_access_key_id

# Get secret access key
terraform output -raw iam_secret_access_key
```

#### c. Configure AWS Credentials

Add Terraform credentials to `~/.aws/credentials`:

```ini
[aflac-terraform]
aws_access_key_id = YOUR_ACCESS_KEY_ID
aws_secret_access_key = YOUR_SECRET_ACCESS_KEY
```

**Note:** This is a NEW profile (`aflac-terraform`), separate from your existing `aflac` profile.

#### d. Configure VS Code Claude Code

```bash
# Using Claude CLI - Point to Terraform resources
claude config bedrock --region us-east-1 --profile aflac-terraform
```

Or manually update `~/.claude/settings.json`:

```json
{
  "bedrock": {
    "region": "us-east-1",
    "profile": "aflac-terraform"
  }
}
```

**To switch back to existing resources:** Change profile to `aflac` instead of `aflac-terraform`.

#### e. Enable Bedrock Model Logging

**Important:** Configure Bedrock to send invocation logs to CloudWatch:

1. Go to AWS Console → Bedrock → Model invocation logging
2. Enable logging
3. Select CloudWatch Logs
4. Log group: `aflac-bedrock-claude-terraform` **(NEW Terraform log group)**
5. Click Save

**Note:** Your existing Bedrock logging to `aflac-bedrock-claude` remains unchanged. This creates a SECOND logging configuration for the Terraform environment.

### 7. Verify Deployment

#### Check Lambda Function

```bash
aws lambda list-functions --profile aflac --region us-east-1 --query 'Functions[?FunctionName==`aflac-quota-enforcer`]'
```

#### Check Dashboard

```bash
# Get dashboard URL
terraform output dashboard_url
```

Open the URL in your browser.

#### Test Quota Enforcement

1. Use VS Code Claude Code to generate responses
2. Monitor token usage in CloudWatch Dashboard
3. When quota exceeded:
   - Lambda applies deny policy
   - Email notification sent
   - Further Bedrock access blocked

## Managing Quotas

### View Current Quota

```bash
aws lambda get-function-configuration \
  --function-name aflac-quota-enforcer \
  --profile aflac \
  --region us-east-1 \
  --query 'Environment.Variables.ALLOWED_TOKENS'
```

### Update Quota (by Pull Request)

Budgets are set in `var.budgets` in `terraform.tfvars`. This is the only file to change. Open a pull request with the new number; an admin approves it, and merging applies it to DynamoDB. Don't edit the usage ledger table by hand.

- Standalone user: `users = { "<name>" = <tokens> }`
- Team: change `budget`, or a member's cap. Member caps must add up to no more than the team budget.

### Add More Users

Add the user to `bedrock_users` in `terraform.tfvars` and give them a budget in `var.budgets`, then run `terraform apply`. Terraform creates the IAM user and seeds their budget row. After that, budget changes go through a pull request as above.

The enforcer can only block users that its IAM role can modify. That role is scoped to the Terraform user, so a user added later needs a Terraform change to the policy in `iam.tf` before it can be blocked.

```bash
terraform apply
```

### Reset User Quota (Unblock)

```bash
aws iam delete-user-policy \
  --user-name aflac-bedrock-claude-nelson \
  --policy-name aflac-bedrock-quota-exceeded \
  --profile aflac
```

## Monitoring

### View Dashboard

```bash
terraform output dashboard_url
```

### Check Current 24-Hour Usage

```bash
aws logs insights query \
  --log-group-name aflac-bedrock-claude \
  --start-time $(date -d '24 hours ago' +%s) \
  --end-time $(date +%s) \
  --query-string 'fields @timestamp | filter schemaType = "ModelInvocationLog" | stats sum(input.inputTokenCount + output.outputTokenCount) as TotalTokens' \
  --profile aflac \
  --region us-east-1
```

### View Lambda Logs

```bash
aws logs tail /aws/lambda/aflac-quota-enforcer --follow --profile aflac --region us-east-1
```

### Check User Policies

```bash
aws iam list-user-policies \
  --user-name aflac-bedrock-claude-nelson \
  --profile aflac
```

## Troubleshooting

### Issue: Lambda Not Triggering

**Check subscription filter:**

```bash
aws logs describe-subscription-filters \
  --log-group-name aflac-bedrock-claude \
  --profile aflac \
  --region us-east-1
```

### Issue: Email Not Received

1. Check SNS subscription status:
   ```bash
   aws sns list-subscriptions-by-topic \
     --topic-arn $(terraform output -raw sns_topic_arn) \
     --profile aflac \
     --region us-east-1
   ```

2. Status should be "Confirmed" (not "PendingConfirmation")

### Issue: User Not Blocked

1. Check if deny policy applied:
   ```bash
   aws iam get-user-policy \
     --user-name aflac-bedrock-claude-nelson \
     --policy-name aflac-bedrock-quota-exceeded \
     --profile aflac
   ```

2. Check Lambda logs for errors

### Issue: Dashboard Shows No Data

1. Verify Bedrock model logging is enabled
2. Make at least one Bedrock request
3. Wait 1-2 minutes for logs to appear
4. Set dashboard time range to "1d" (24 hours)

## Cost Estimate

| Service | Monthly Cost |
|---------|--------------|
| Lambda (1M requests) | ~$0.20 |
| CloudWatch Logs (1GB) | ~$0.50 |
| CloudWatch Dashboard | $3.00 |
| SNS (email) | ~$0.00 |
| **Total** | **~$3.70/month** |

## Cleanup

To destroy Terraform-managed resources:

```bash
terraform destroy
```

**What Gets Deleted (Terraform resources only):**
- ✅ IAM user: `aflac-bedrock-claude-nelson-terraform`
- ✅ Lambda: `aflac-quota-enforcer-terraform`
- ✅ CloudWatch Log Group: `aflac-bedrock-claude-terraform`
- ✅ SNS Topic: `aflac-bedrock-quota-alerts-terraform`
- ✅ Dashboard: `bedrock-claude-invocation-metrics-terraform`

**What Remains Untouched (existing resources):**
- ❌ IAM user: `aflac-bedrock-claude-nelson` (existing, NOT deleted)
- ❌ Lambda: `aflac-quota-enforcer` (existing, NOT deleted)
- ❌ CloudWatch Log Group: `aflac-bedrock-claude` (existing, NOT deleted)
- ❌ SNS Topic: `aflac-bedrock-quota-alerts` (existing, NOT deleted)
- ❌ Dashboard: `bedrock-claude-invocation-metrics` (existing, NOT deleted)

**Safe to destroy!** Your existing setup for troubleshooting remains intact. ✅

Type `yes` when prompted.

## File Structure

```
Terraform/
├── main.tf                 # Provider configuration
├── variables.tf            # Variable definitions
├── terraform.tfvars        # Variable values (you create this)
├── outputs.tf              # Output values
├── iam.tf                  # IAM users, roles, policies
├── lambda.tf               # Lambda function
├── cloudwatch.tf           # Log groups, subscription, dashboard
├── sns.tf                  # SNS topic and subscription
├── lambda/
│   └── quota_enforcer.py   # Lambda function code
└── README.md               # This file
```

## Security Best Practices

1. **Secure Credentials**: Store IAM access keys in secrets manager (not in code)
2. **Least Privilege**: IAM policies follow least privilege principle
3. **Encryption**: Enable encryption at rest for CloudWatch Logs
4. **Access Control**: Restrict SNS topic publish to Lambda only
5. **Rotation**: Rotate IAM access keys regularly

## Support

For issues or questions:
1. Check CloudWatch Logs: `/aws/lambda/aflac-quota-enforcer`
2. Review Lambda execution errors
3. Verify IAM permissions
4. Check AWS Bedrock logging configuration

## Version History

- **v1.0** - Initial release
  - IAM user with Bedrock permissions
  - Lambda quota enforcement
  - SNS email notifications
  - CloudWatch dashboard

## License

This infrastructure is for internal use only - Pace-Aflac-POC project.
