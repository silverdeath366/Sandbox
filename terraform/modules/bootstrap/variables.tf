variable "project_name" {
  description = "Project name for resource naming"
  type        = string
}

variable "aws_region" {
  description = "AWS region for resources"
  type        = string
  default     = "us-east-1"
}

variable "state_bucket_name" {
  description = "Name of the S3 bucket for Terraform state"
  type        = string
}

variable "state_lock_table_name" {
  description = "Name of the DynamoDB table for state locking"
  type        = string
}

variable "state_key_prefix" {
  description = "Prefix for state file key (e.g., environment name)"
  type        = string
  default     = ""
}

variable "output_backend_config" {
  description = "Whether to output backend configuration to file"
  type        = bool
  default     = false
}

variable "backend_config_file" {
  description = "Path to output backend configuration file"
  type        = string
  default     = "backend-config.tf"
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}

