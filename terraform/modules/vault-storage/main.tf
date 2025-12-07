# Vault Storage Module
# Creates S3 bucket, KMS key, and IAM role for Vault storage backend with auto-unseal

terraform {
  required_version = ">= 1.5.0"
  
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# Data sources
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# S3 Bucket for Vault Storage
resource "aws_s3_bucket" "vault_storage" {
  bucket = "${var.project_name}-vault-storage"

  tags = merge(
    var.tags,
    {
      Name        = "${var.project_name}-vault-storage"
      Description = "Vault backend storage bucket"
      ManagedBy   = "Terraform"
    }
  )

  lifecycle {
    prevent_destroy = true  # Prevent accidental deletion
  }
}

# S3 Bucket Versioning
resource "aws_s3_bucket_versioning" "vault_storage" {
  bucket = aws_s3_bucket.vault_storage.id

  versioning_configuration {
    status = "Enabled"
  }
}

# S3 Bucket Encryption (KMS)
resource "aws_s3_bucket_server_side_encryption_configuration" "vault_storage" {
  bucket = aws_s3_bucket.vault_storage.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.vault_storage.arn
    }
    bucket_key_enabled = true
  }
}

# S3 Bucket Public Access Block
resource "aws_s3_bucket_public_access_block" "vault_storage" {
  bucket = aws_s3_bucket.vault_storage.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# KMS Key for Vault Storage Encryption & Auto-Unseal
resource "aws_kms_key" "vault_storage" {
  description             = "KMS key for Vault storage encryption and auto-unseal"
  deletion_window_in_days = 30  # 30 day deletion window for safety
  enable_key_rotation     = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "Enable IAM User Permissions"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "Allow Vault Service Account via OIDC"
        Effect = "Allow"
        Principal = {
          Federated = var.oidc_provider_arn
        }
        Action = [
          "kms:Encrypt",
          "kms:Decrypt",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:DescribeKey"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "${replace(var.oidc_provider_url, "https://", "")}:sub" = "system:serviceaccount:${var.vault_namespace}:vault"
            "${replace(var.oidc_provider_url, "https://", "")}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = merge(
    var.tags,
    {
      Name        = "${var.project_name}-vault-storage-kms"
      Description = "KMS key for Vault storage and auto-unseal"
      ManagedBy   = "Terraform"
    }
  )

  lifecycle {
    prevent_destroy = true  # Prevent accidental deletion
  }
}

# KMS Alias
resource "aws_kms_alias" "vault_storage" {
  name          = "alias/${var.project_name}-vault-storage"
  target_key_id = aws_kms_key.vault_storage.key_id
}

# IAM Role for Vault Service Account (IRSA)
data "aws_iam_policy_document" "vault_storage_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${replace(var.oidc_provider_url, "https://", "")}:sub"
      values   = ["system:serviceaccount:${var.vault_namespace}:vault"]
    }

    condition {
      test     = "StringEquals"
      variable = "${replace(var.oidc_provider_url, "https://", "")}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "vault_storage" {
  name               = "${var.project_name}-vault-storage-role"
  assume_role_policy = data.aws_iam_policy_document.vault_storage_trust.json

  tags = merge(
    var.tags,
    {
      Name        = "${var.project_name}-vault-storage-role"
      Description = "IAM role for Vault to access S3 and KMS"
      ManagedBy   = "Terraform"
    }
  )
}

# IAM Policy for Vault to access S3
data "aws_iam_policy_document" "vault_s3_access" {
  statement {
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
      "s3:DeleteObject",
      "s3:ListBucket"
    ]
    resources = [
      aws_s3_bucket.vault_storage.arn,
      "${aws_s3_bucket.vault_storage.arn}/*"
    ]
  }
}

resource "aws_iam_role_policy" "vault_s3_access" {
  name   = "${var.project_name}-vault-s3-access"
  role   = aws_iam_role.vault_storage.id
  policy = data.aws_iam_policy_document.vault_s3_access.json
}

# IAM Policy for Vault to access KMS (for auto-unseal)
data "aws_iam_policy_document" "vault_kms_access" {
  statement {
    effect = "Allow"
    actions = [
      "kms:Encrypt",
      "kms:Decrypt",
      "kms:ReEncrypt*",
      "kms:GenerateDataKey*",
      "kms:DescribeKey"
    ]
    resources = [
      aws_kms_key.vault_storage.arn
    ]
  }
}

resource "aws_iam_role_policy" "vault_kms_access" {
  name   = "${var.project_name}-vault-kms-access"
  role   = aws_iam_role.vault_storage.id
  policy = data.aws_iam_policy_document.vault_kms_access.json
}

