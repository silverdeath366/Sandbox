output "s3_bucket_name" {
  description = "Name of the S3 bucket for Vault storage"
  value       = aws_s3_bucket.vault_storage.id
}

output "s3_bucket_arn" {
  description = "ARN of the S3 bucket for Vault storage"
  value       = aws_s3_bucket.vault_storage.arn
}

output "kms_key_id" {
  description = "ID of the KMS key for Vault storage and auto-unseal"
  value       = aws_kms_key.vault_storage.key_id
}

output "kms_key_arn" {
  description = "ARN of the KMS key for Vault storage and auto-unseal"
  value       = aws_kms_key.vault_storage.arn
}

output "iam_role_arn" {
  description = "ARN of the IAM role for Vault service account (IRSA)"
  value       = aws_iam_role.vault_storage.arn
}

output "iam_role_name" {
  description = "Name of the IAM role for Vault service account"
  value       = aws_iam_role.vault_storage.name
}

