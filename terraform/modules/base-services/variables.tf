variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "karpenter_controller_role_arn" {
  description = "ARN of the IAM role for Karpenter controller"
  type        = string
}

variable "karpenter_instance_profile_name" {
  description = "Name of the instance profile for Karpenter nodes"
  type        = string
  default     = ""
}

variable "karpenter_queue_name" {
  description = "Name of the SQS queue for Karpenter interruptions"
  type        = string
  default     = ""
}

variable "tags" {
  description = "Tags to apply to resources"
  type        = map(string)
  default     = {}
}

variable "ebs_csi_driver_role_arn" {
  description = "ARN of the IAM role for EBS CSI driver (IRSA)"
  type        = string
}

variable "aws_region" {
  description = "AWS region for the cluster"
  type        = string
}

variable "vault_storage_bucket" {
  description = "S3 bucket name for Vault storage backend"
  type        = string
}

variable "vault_storage_region" {
  description = "AWS region for Vault S3 storage"
  type        = string
}

variable "vault_kms_key_id" {
  description = "KMS key ID for Vault auto-unseal"
  type        = string
}

variable "vault_iam_role_arn" {
  description = "ARN of IAM role for Vault service account (IRSA)"
  type        = string
}

