#!/bin/bash
# Bedrock Quota Enforcement - Deployment Script

set -e

echo "=================================="
echo "Bedrock Quota Enforcement Deployment"
echo "=================================="
echo ""

# Check if terraform.tfvars exists
if [ ! -f "terraform.tfvars" ]; then
    echo "⚠️  terraform.tfvars not found!"
    echo "Creating from terraform.tfvars.example..."
    cp terraform.tfvars.example terraform.tfvars
    echo "✅ Created terraform.tfvars"
    echo ""
    echo "⚠️  Please edit terraform.tfvars with your settings:"
    echo "   - email_address"
    echo "   - Other variables as needed"
    echo ""
    read -p "Press Enter after editing terraform.tfvars..."
fi

# Initialize Terraform
echo "1️⃣  Initializing Terraform..."
terraform init
echo ""

# Validate configuration
echo "2️⃣  Validating configuration..."
terraform validate
echo ""

# Show plan
echo "3️⃣  Generating deployment plan..."
terraform plan -out=terraform.tfplan
echo ""

# Ask for confirmation
read -p "Deploy infrastructure? (yes/no): " CONFIRM
if [ "$CONFIRM" != "yes" ]; then
    echo "❌ Deployment cancelled"
    exit 0
fi

# Apply
echo ""
echo "4️⃣  Deploying infrastructure..."
terraform apply terraform.tfplan
echo ""

# Show outputs
echo "=================================="
echo "✅ Deployment Complete!"
echo "=================================="
echo ""

echo "5️⃣  Post-Deployment Steps:"
echo ""

echo "a) Confirm SNS Email Subscription"
echo "   Check your email and click the confirmation link"
echo ""

echo "b) Get IAM Credentials:"
echo "   Access Key ID:"
terraform output -raw iam_access_key_id
echo ""
echo "   Secret Access Key:"
terraform output -raw iam_secret_access_key
echo ""
echo ""

echo "c) Add to ~/.aws/credentials:"
echo "   [aflac-terraform]"
echo "   aws_access_key_id = $(terraform output -raw iam_access_key_id)"
echo "   aws_secret_access_key = <secret_from_above>"
echo ""

echo "d) View Dashboard:"
terraform output dashboard_url
echo ""

echo "e) Bedrock model invocation logging is set by Terraform (log group: aflac-bedrock-claude-terraform)"
echo ""

echo "=================================="
echo "Deployment Summary:"
echo "=================================="
terraform output
echo ""

echo "✅ Setup complete!"
echo ""
echo "To test: Use VS Code Claude Code with Bedrock"
echo "To reset quota: aws iam delete-user-policy --user-name aflac-bedrock-claude-nelson-terraform --policy-name aflac-bedrock-quota-exceeded --profile aflac"
echo ""
