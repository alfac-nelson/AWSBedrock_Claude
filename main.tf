terraform {
  required_version = ">= 1.4"

  # Uncomment after the state bucket and KMS key from the bootstrap runbook exist.
  backend "s3" {
    bucket       = "aflac-state-bucket"
    key          = "aflac/bedrock/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    # profile      = "aflac"   ## enable if needed to run from local machine
    kms_key_id   = "arn:aws:kms:us-east-1:834829128384:key/8f7d1367-ac44-4f1e-9616-5619bd27d757"
    use_lockfile = true
  }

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
  profile = var.aws_profile == "" ? null : var.aws_profile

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
