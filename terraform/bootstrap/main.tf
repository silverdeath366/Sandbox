# Bootstrap Terraform Configuration
# Run this FIRST to create S3 backend and DynamoDB table
# Then configure backend in environments/*/main.tf to use these resources

terraform {
  required_version = ">= 1.5.0"
  
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.4"
    }
  }

  # Use local backend for bootstrap (chicken-egg problem)
  backend "local" {
    path = "terraform.tfstate"
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.common_tags
  }
}

locals {
  project_name = "devops-sandbox"
  common_tags = merge(
    {
      Project     = "week-0"
      Environment = "bootstrap"
      Owner       = var.owner_name
      ManagedBy   = "Terraform"
    },
    var.additional_tags
  )
}

# Bootstrap Module - Creates Backend Infrastructure
module "bootstrap" {
  source = "../modules/bootstrap"

  project_name         = local.project_name
  aws_region          = var.aws_region
  state_bucket_name   = var.state_bucket_name
  state_lock_table_name = var.state_lock_table_name
  state_key_prefix    = "environments"  # Will be overridden per environment
  output_backend_config = false
  tags                = local.common_tags
}

