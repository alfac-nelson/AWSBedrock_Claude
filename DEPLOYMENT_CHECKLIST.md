# Deployment Checklist - Bedrock Quota Enforcement

## Pre-Deployment

- [ ] AWS CLI installed and configured with `aflac` profile
- [ ] Terraform >= 1.0 installed
- [ ] AWS Bedrock access enabled in account
- [ ] Email address confirmed for notifications

## Deployment Steps

### 1. Configure Variables
- [ ] Copy `terraform.tfvars.example` to `terraform.tfvars`
- [ ] Update `email_address` in terraform.tfvars
- [ ] Review the initial token limit in `lambda.tf` (100 for the Terraform user; change it later in the Lambda console)
- [ ] Review other variables

### 2. Initialize and Deploy
- [ ] Run `terraform init`
- [ ] Run `terraform plan` (review changes)
- [ ] Run `terraform apply`
- [ ] Confirm with `yes`

### 3. Post-Deployment Configuration

#### A. SNS Email Confirmation
- [ ] Check inbox for "AWS Notification - Subscription Confirmation"
- [ ] Click "Confirm subscription" link
- [ ] Verify status: `aws sns list-subscriptions-by-topic --topic-arn <arn> --profile aflac`

#### B. Configure AWS Credentials
- [ ] Get access key: `terraform output -raw iam_access_key_id`
- [ ] Get secret key: `terraform output -raw iam_secret_access_key`
- [ ] Add to `~/.aws/credentials`:
```ini
[aflac-terraform]
aws_access_key_id = <key_id>
aws_secret_access_key = <secret_key>
```

#### C. Verify Bedrock Model Logging (set by Terraform)
- [ ] Confirm in AWS Console → Bedrock → Settings → Model invocation logging that CloudWatch Logs is on, with log group `aflac-bedrock-claude-terraform`
- [ ] Only change it by hand if the console shows a different log group

#### D. Configure VS Code Claude Code
- [ ] Run: `claude config bedrock --region us-east-1 --profile aflac-terraform`
- [ ] OR manually update `~/.claude/settings.json`:
```json
{
  "bedrock": {
    "region": "us-east-1",
    "profile": "aflac-terraform"
  }
}
```

## Verification Steps

### 1. Verify Lambda Function
- [ ] Check function exists:
```bash
aws lambda get-function --function-name aflac-quota-enforcer --profile aflac --region us-east-1
```

### 2. Verify Subscription Filter
- [ ] Check filter exists:
```bash
aws logs describe-subscription-filters --log-group-name aflac-bedrock-claude --profile aflac --region us-east-1
```

### 3. Verify Dashboard
- [ ] Get URL: `terraform output dashboard_url`
- [ ] Open in browser
- [ ] Verify widgets load (may be empty until first Bedrock request)

### 4. Test Quota Enforcement

#### A. Make Bedrock Request
- [ ] Open VS Code
- [ ] Use Claude Code to generate a response
- [ ] Verify request succeeds

#### B. Check CloudWatch Logs
- [ ] Go to CloudWatch → Log groups → `aflac-bedrock-claude`
- [ ] Verify invocation logs appear
- [ ] Check log format includes `identity.arn`, `input.inputTokenCount`, `output.outputTokenCount`

#### C. Check Dashboard
- [ ] Refresh CloudWatch Dashboard
- [ ] Set time range to "1d" (24 hours)
- [ ] Verify token usage appears in both widgets

#### D. Verify Lambda Triggers
- [ ] Check Lambda logs: `/aws/lambda/aflac-quota-enforcer`
- [ ] Should see: "User: aflac-bedrock-claude-nelson, Used: X, Allowed: 8500"

#### E. Test Quota Exceeded (Optional)
- [ ] Temporarily lower quota in Lambda env var
- [ ] Make requests until quota exceeded
- [ ] Verify:
  - [ ] Email received with token counts
  - [ ] Deny policy applied to IAM user
  - [ ] Next Bedrock request fails with AccessDenied

#### F. Reset Quota
- [ ] Remove deny policy:
```bash
aws iam delete-user-policy --user-name aflac-bedrock-claude-nelson --policy-name aflac-bedrock-quota-exceeded --profile aflac
```
- [ ] Verify access restored

## Troubleshooting

### Lambda Not Triggering
- Check subscription filter filter pattern: `{ $.identity.arn = "*" }`
- Check Lambda permissions allow CloudWatch Logs to invoke
- Check CloudWatch Logs format matches expected schema

### Email Not Received
- Verify SNS subscription is "Confirmed"
- Check spam/junk folder
- Test SNS directly: `aws sns publish --topic-arn <arn> --message "Test" --profile aflac`

### Dashboard Empty
- Verify Bedrock logging is enabled
- Make at least one Bedrock request
- Wait 1-2 minutes for logs to propagate
- Set dashboard time range to "1d"

### User Not Blocked
- Check if deny policy exists: `aws iam get-user-policy --user-name <name> --policy-name aflac-bedrock-quota-exceeded`
- Check Lambda logs for errors
- Verify token count exceeds quota

## Maintenance

### Update Quota
1. Open the Lambda console → `aflac-quota-enforcer-terraform` → Configuration → Environment variables
2. Edit `ALLOWED_TOKENS` (JSON map of user name to token limit) and save. No `terraform apply` is needed.

### Add Users
1. Add the user to `ALLOWED_TOKENS` in the Lambda console.
2. If the user must be blockable, widen the IAM scope in `iam.tf` (`lambda_iam_modify`) and run `terraform apply`.

Note: the Terraform cleanup on destroy only resets the Terraform-managed user's deny policy. Any other user blocked by the enforcer must be reset manually.

### View Current Usage
```bash
# 24-hour usage
aws logs insights query --log-group-name aflac-bedrock-claude \
  --start-time $(date -d '24 hours ago' +%s) \
  --end-time $(date +%s) \
  --query-string 'fields @timestamp | filter schemaType = "ModelInvocationLog" | stats sum(input.inputTokenCount + output.outputTokenCount) as TotalTokens' \
  --profile aflac --region us-east-1
```

## Success Criteria

- [x] All Terraform resources created successfully
- [x] SNS email subscription confirmed
- [x] VS Code configured with IAM credentials
- [x] Bedrock model logging enabled
- [x] CloudWatch Dashboard shows token usage
- [x] Lambda function triggers on Bedrock requests
- [x] Quota enforcement works (deny policy applied when exceeded)
- [x] Email notifications received

## Cleanup (if needed)

To remove all infrastructure:

```bash
terraform destroy
```

⚠️  **Warning:** This will delete all resources including IAM user, access keys, logs, and dashboard.

## Support Contacts

- AWS Account: 834829128384
- Project: Pace-Aflac-POC
- Region: us-east-1
- Profile: aflac

## Notes

- Cost: ~$3.70/month
- Log retention: 7 days
- Quota window: 24 hours (rolling)
- Default quota: 8500 tokens
