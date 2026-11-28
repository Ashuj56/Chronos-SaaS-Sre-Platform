# =============================================================================
# Bootstrap — Remote State Backend
#
# Run ONCE manually before anything else:
#   cd infra/bootstrap
#   terraform init
#   terraform apply
#
# This creates the S3 bucket + DynamoDB table that all other Terraform
# workspaces use as their remote backend.
# DO NOT add this module to a backend block — it manages its own state locally.
# =============================================================================

terraform {
  required_version = ">= 1.7"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
  # Bootstrap state is kept LOCAL (the chicken-and-egg problem).
  # Commit the generated terraform.tfstate into a secure location or use
  # a separate pre-existing bucket. Never commit it to this repo.
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "saas-platform"
      ManagedBy   = "terraform"
      Environment = "bootstrap"
    }
  }
}

variable "aws_region" {
  description = "AWS region for the backend resources"
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Project identifier used in resource names"
  type        = string
  default     = "saas-platform"
}

# ── S3 Bucket — Terraform state storage ──────────────────────────────────────
resource "aws_s3_bucket" "tf_state" {
  # Bucket names must be globally unique — the random suffix handles this
  bucket = "${var.project}-tfstate-${random_id.suffix.hex}"

  # Prevent accidental deletion of the state bucket
  lifecycle {
    prevent_destroy = true
  }
}

resource "random_id" "suffix" {
  byte_length = 4
}

resource "aws_s3_bucket_versioning" "tf_state" {
  bucket = aws_s3_bucket.tf_state.id
  versioning_configuration {
    status = "Enabled"   # Versioning lets you roll back a corrupted state
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tf_state" {
  bucket = aws_s3_bucket.tf_state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "tf_state" {
  bucket                  = aws_s3_bucket.tf_state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ── DynamoDB Table — State locking ───────────────────────────────────────────
# Prevents concurrent applies from corrupting state (the LockID key is mandatory)
resource "aws_dynamodb_table" "tf_lock" {
  name         = "${var.project}-tflock"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "LockID"

  attribute {
    name = "LockID"
    type = "S"
  }
}

# ── Outputs — Copy these into infra/environments/dev/backend.tf ──────────────
output "state_bucket_name" {
  value       = aws_s3_bucket.tf_state.bucket
  description = "S3 bucket name for Terraform remote state"
}

output "lock_table_name" {
  value       = aws_dynamodb_table.tf_lock.name
  description = "DynamoDB table name for state locking"
}
