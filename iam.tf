# IAM users for Bedrock access
resource "aws_iam_user" "bedrock_user" {
  for_each = toset(var.bedrock_users)

  name = each.key

  tags = {
    Name        = each.key
    Description = "IAM user for AWS Bedrock Claude access"
  }
}

# The quota deny policy lives outside Terraform state, so remove it before the user is destroyed
resource "terraform_data" "clear_quota_deny" {
  for_each = toset(var.bedrock_users)

  triggers_replace = {
    user    = each.key
    profile = var.aws_profile
    policy  = "${var.resource_prefix}bedrock-quota-exceeded"
  }

  depends_on = [aws_iam_user.bedrock_user]

  provisioner "local-exec" {
    when        = destroy
    interpreter = ["PowerShell", "-NoProfile", "-Command"]
    command     = "aws iam delete-user-policy --user-name ${self.triggers_replace.user} --policy-name ${self.triggers_replace.policy} --profile ${self.triggers_replace.profile}; exit 0"
  }
}

# IAM access keys, one per user
resource "aws_iam_access_key" "bedrock_user_key" {
  for_each = aws_iam_user.bedrock_user

  user = each.value.name
}

# IAM Policy for Bedrock invoke permissions, one per user
resource "aws_iam_user_policy" "bedrock_invoke" {
  for_each = aws_iam_user.bedrock_user

  name = "${var.resource_prefix}bedrock-claude-invoke"
  user = each.value.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "BedrockInvokeModel"
        Effect = "Allow"
        Action = [
          "bedrock:InvokeModel",
          "bedrock:InvokeModelWithResponseStream"
        ]
        Resource = "*"
      }
    ]
  })
}

# IAM Role for Lambda execution
resource "aws_iam_role" "lambda_role" {
  name = "${var.lambda_function_name}-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = {
    Name = "${var.lambda_function_name}-role"
  }
}

# Lambda CloudWatch Logs permissions
resource "aws_iam_role_policy" "lambda_logs_query" {
  name = "${var.resource_prefix}lambda-logs-query"
  role = aws_iam_role.lambda_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "QueryLogs"
        Effect = "Allow"
        Action = [
          "logs:StartQuery",
          "logs:GetQueryResults",
          "logs:StopQuery"
        ]
        Resource = "*"
      },
      {
        Sid    = "CreateLogGroup"
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = [
          for name in [
            var.lambda_function_name,
            "${var.resource_prefix}usage-processor",
            "${var.resource_prefix}budget-sync",
            "${var.resource_prefix}quota-restorer"
          ] : "arn:aws:logs:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/${name}:*"
        ]
      }
    ]
  })
}

# Lambda IAM user policy modification permissions
resource "aws_iam_role_policy" "lambda_iam_modify" {
  name = "${var.resource_prefix}lambda-iam-modify"
  role = aws_iam_role.lambda_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ModifyUserPolicy"
        Effect = "Allow"
        Action = [
          "iam:PutUserPolicy",
          "iam:DeleteUserPolicy"
        ]
        Resource = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:user/*"
      }
    ]
  })
}

# Lambda SNS publish permissions
resource "aws_iam_role_policy" "lambda_sns_publish" {
  name = "${var.resource_prefix}lambda-sns-publish"
  role = aws_iam_role.lambda_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "SendQuotaAlerts"
        Effect = "Allow"
        Action = [
          "sns:Publish"
        ]
        Resource = aws_sns_topic.quota_alerts.arn
      }
    ]
  })
}

resource "aws_iam_role_policy" "lambda_ledger" {

  name = "${var.resource_prefix}ledger"

  role = aws_iam_role.lambda_role.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect = "Allow"

        Action = [
          "dynamodb:GetItem",
          "dynamodb:PutItem",
          "dynamodb:UpdateItem",
          "dynamodb:Query",
          "dynamodb:Scan"
        ]

        Resource = [
          aws_dynamodb_table.usage_ledger.arn
        ]
      },
      {
        Effect = "Allow"

        Action = [
          "cloudwatch:PutMetricData"
        ]

        Resource = "*"
      }
    ]
  })
}

resource "aws_iam_role_policy" "lambda_budget_stream" {
  name = "${var.resource_prefix}budget-stream"
  role = aws_iam_role.lambda_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "dynamodb:DescribeStream",
          "dynamodb:GetRecords",
          "dynamodb:GetShardIterator",
          "dynamodb:ListStreams"
        ]
        Resource = aws_dynamodb_table.usage_ledger.stream_arn
      }
    ]
  })
}

resource "aws_iam_role_policy" "lambda_metrics" {

  name = "${var.resource_prefix}metrics"

  role = aws_iam_role.lambda_role.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect = "Allow"

        Action = [
          "cloudwatch:PutMetricData"
        ]

        Resource = "*"
      }
    ]
  })
}

# IAM role that lets Amazon Bedrock write model invocation logs to CloudWatch
resource "aws_iam_role" "bedrock_logging" {
  name = "${var.resource_prefix}bedrock-logging${var.resource_suffix}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "bedrock.amazonaws.com"
        }
        Action = "sts:AssumeRole"
        Condition = {
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.current.account_id
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "bedrock_logging" {
  name = "${var.resource_prefix}bedrock-logging-write"
  role = aws_iam_role.bedrock_logging.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "WriteInvocationLogs"
        Effect = "Allow"
        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "${aws_cloudwatch_log_group.bedrock_logs.arn}:*"
      }
    ]
  })
}
