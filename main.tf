terraform {
  required_version = ">= 1.4"

  # Uncomment after the state bucket and KMS key from the bootstrap runbook exist.
  # backend "s3" {
  #   bucket       = "<state-bucket>"
  #   key          = "bedrock-claude/terraform.tfstate"
  #   region       = "ap-northeast-1"
  #   encrypt      = true
  #   kms_key_id   = "<state-kms-key-arn>"
  #   use_lockfile = true
  # }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }
}

provider "aws" {
  region  = var.aws_region
  profile = var.aws_profile

  default_tags {
    tags = {
      Project     = var.project_tag
      ManagedBy   = "Terraform"
      Environment = var.environment
    }
  }
}

# Data source for current AWS account
data "aws_caller_identity" "current" {}

# Data source for current AWS region
data "aws_region" "current" {}
