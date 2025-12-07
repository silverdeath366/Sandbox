# Production Environment Configuration
# Organization: sandbox
# Environment: production
# This file orchestrates the deployment of all modules for the production environment
# Backend is created as part of this infrastructure (no separate bootstrap needed)

terraform {
  required_version = ">= 1.5.0"
  
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.23"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.11"
    }
    kubectl = {
      source  = "gavinbunney/kubectl"
      version = "~> 1.14"
    }
  }

  # Backend configuration
  # Using local backend for now (can switch to S3 backend later)
  # For production, consider using S3 backend for state management
  backend "local" {
    path = "terraform.tfstate.local"
  }
  
  # S3 backend (commented out - use local backend for temporary projects):
  # backend "s3" {
  #   bucket         = "sandbox-production-tfstate"
  #   key            = "sandbox/production/terraform.tfstate"
  #   region         = "us-east-1"
  #   dynamodb_table = "sandbox-production-tfstate-lock"
  #   encrypt        = true
  # }
}

# Configure AWS Provider
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.common_tags
  }
}

# Configure Kubernetes Provider
provider "kubernetes" {
  host                   = module.eks.cluster_endpoint
  cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args = [
      "eks",
      "get-token",
      "--cluster-name",
      module.eks.cluster_name
    ]
  }
}

# Configure Helm Provider
provider "helm" {
  kubernetes {
    host                   = module.eks.cluster_endpoint
    cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)

    exec {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args = [
        "eks",
        "get-token",
        "--cluster-name",
        module.eks.cluster_name
      ]
    }
  }
}

# Configure kubectl Provider
provider "kubectl" {
  host                   = module.eks.cluster_endpoint
  cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)
  load_config_file       = false

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args = [
      "eks",
      "get-token",
      "--cluster-name",
      module.eks.cluster_name
    ]
  }
}

# Local values
locals {
  org         = "sandbox"
  environment = "production"
  project_name = "${local.org}-${local.environment}"
  common_tags = merge(
    {
      Project     = local.project_name
      Environment = local.environment
      Org         = local.org
      Owner       = var.owner_name
    },
    var.additional_tags
  )
}

# Backend Resources - Skip creation if they already exist
# Set create_backend_resources = false in terraform.tfvars if bucket/table already exist
resource "aws_s3_bucket" "terraform_state" {
  count  = var.create_backend_resources ? 1 : 0
  bucket = "${local.org}-${local.environment}-tfstate"

  tags = merge(
    local.common_tags,
    {
      Name        = "${local.project_name}-tfstate"
      Description = "Terraform state storage"
    }
  )

  lifecycle {
    prevent_destroy = false
  }
}

resource "aws_s3_bucket_versioning" "terraform_state" {
  count  = var.create_backend_resources ? 1 : 0
  bucket = aws_s3_bucket.terraform_state[0].id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "terraform_state" {
  count  = var.create_backend_resources ? 1 : 0
  bucket = aws_s3_bucket.terraform_state[0].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "terraform_state" {
  count  = var.create_backend_resources ? 1 : 0
  bucket = aws_s3_bucket.terraform_state[0].id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_dynamodb_table" "terraform_state_lock" {
  count        = var.create_backend_resources ? 1 : 0
  name         = "${local.org}-${local.environment}-tfstate-lock"
  billing_mode = "PROVISIONED"
  read_capacity  = 5
  write_capacity = 5
  hash_key       = "LockID"

  attribute {
    name = "LockID"
    type = "S"
  }

  tags = merge(
    local.common_tags,
    {
      Name        = "${local.project_name}-tfstate-lock"
      Description = "Terraform state locking"
    }
  )

  lifecycle {
    prevent_destroy = false
  }
}

# VPC Module
module "vpc" {
  source = "../../modules/vpc"

  vpc_cidr          = var.vpc_cidr
  public_subnet_cidr  = var.public_subnet_cidr
  private_subnet_cidr = var.private_subnet_cidr
  project_name      = local.project_name
  tags              = local.common_tags
}

# EKS Module
module "eks" {
  source = "../../modules/eks"

  project_name       = local.project_name
  private_subnet_ids = module.vpc.private_subnet_ids  # Use all private subnets (plural - 2 AZs)
  kubernetes_version = var.kubernetes_version
  node_instance_types = var.node_instance_types
  node_desired_size  = var.node_desired_size
  node_min_size      = var.node_min_size
  node_max_size      = var.node_max_size
  node_disk_size     = var.node_disk_size
  eks_public_access_cidrs = var.eks_public_access_cidrs
  tags               = local.common_tags

  depends_on = [module.vpc]
}

# Tag subnets for Karpenter discovery (all subnets)
resource "aws_ec2_tag" "private_subnet_karpenter" {
  count       = length(module.vpc.private_subnet_ids)
  resource_id = module.vpc.private_subnet_ids[count.index]
  key         = "karpenter.sh/discovery"
  value       = module.eks.cluster_name
}

resource "aws_ec2_tag" "public_subnet_karpenter" {
  count       = length(module.vpc.public_subnet_ids)
  resource_id = module.vpc.public_subnet_ids[count.index]
  key         = "karpenter.sh/discovery"
  value       = module.eks.cluster_name
}

# Tag security groups for Karpenter
resource "aws_ec2_tag" "cluster_security_group_karpenter" {
  resource_id = module.eks.cluster_security_group_id
  key         = "karpenter.sh/discovery"
  value       = module.eks.cluster_name
}

# Create instance profile for Karpenter nodes (reusing EKS node group role)
# Note: We use the role name from EKS module output - the role is created in the EKS module
resource "aws_iam_instance_profile" "karpenter" {
  name = "${local.project_name}-karpenter-node-instance-profile"
  role = module.eks.node_group_role_name  # Use role name directly from module output

  tags = local.common_tags

  depends_on = [module.eks]
}

# Attach SSM policy to node group role for Karpenter nodes
resource "aws_iam_role_policy_attachment" "karpenter_node_ssm_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
  role       = module.eks.node_group_role_name  # Use role name directly

  depends_on = [module.eks]
}

# SQS Queue for Karpenter interruptions
resource "aws_sqs_queue" "karpenter_interruptions" {
  name                      = "${local.project_name}-karpenter-interruptions"
  message_retention_seconds = 300

  tags = local.common_tags
}

# SNS Topic for Karpenter Spot interruptions
resource "aws_sns_topic" "karpenter_interruptions" {
  name = "${local.project_name}-karpenter-interruptions"

  tags = local.common_tags
}

# SNS Topic Subscription
resource "aws_sns_topic_subscription" "karpenter_interruptions" {
  topic_arn = aws_sns_topic.karpenter_interruptions.arn
  protocol  = "sqs"
  endpoint  = aws_sqs_queue.karpenter_interruptions.arn
}

# SQS Queue Policy
resource "aws_sqs_queue_policy" "karpenter_interruptions" {
  queue_url = aws_sqs_queue.karpenter_interruptions.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "events.amazonaws.com"
        }
        Action   = "sqs:SendMessage"
        Resource = aws_sqs_queue.karpenter_interruptions.arn
      },
      {
        Effect = "Allow"
        Principal = {
          Service = "sqs.amazonaws.com"
        }
        Action   = "sqs:SendMessage"
        Resource = aws_sqs_queue.karpenter_interruptions.arn
      }
    ]
  })
}

# EventBridge Rule for Spot Instance Interruptions
resource "aws_cloudwatch_event_rule" "spot_interruption" {
  name        = "${local.project_name}-spot-interruption"
  description = "Capture Spot instance interruptions"

  event_pattern = jsonencode({
    source      = ["aws.ec2"]
    detail-type = ["EC2 Spot Instance Interruption Warning"]
  })

  tags = local.common_tags
}

resource "aws_cloudwatch_event_target" "spot_interruption" {
  rule      = aws_cloudwatch_event_rule.spot_interruption.name
  target_id = "SpotInterruptionTarget"
  arn       = aws_sns_topic.karpenter_interruptions.arn
}

# Vault Storage Module (S3 + KMS)
module "vault_storage" {
  source = "../../modules/vault-storage"

  project_name     = local.project_name
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url
  vault_namespace  = "base-services"
  tags             = local.common_tags

  depends_on = [module.eks]
}

# Base Services Module
module "base_services" {
  source = "../../modules/base-services"

  cluster_name                   = module.eks.cluster_name
  aws_region                     = var.aws_region
  karpenter_controller_role_arn  = module.eks.karpenter_controller_role_arn
  karpenter_instance_profile_name = aws_iam_instance_profile.karpenter.name
  karpenter_queue_name           = aws_sqs_queue.karpenter_interruptions.name
  ebs_csi_driver_role_arn        = module.eks.ebs_csi_driver_role_arn
  vault_storage_bucket           = module.vault_storage.s3_bucket_name
  vault_storage_region           = var.aws_region
  vault_kms_key_id              = module.vault_storage.kms_key_id
  vault_iam_role_arn            = module.vault_storage.iam_role_arn
  tags                           = local.common_tags

  depends_on = [
    module.eks,
    module.vault_storage,
    aws_iam_instance_profile.karpenter,
    aws_sqs_queue.karpenter_interruptions
  ]
}

# CloudWatch Billing Alerts
module "billing_alerts" {
  source = "../../modules/billing-alerts"

  project_name = local.project_name
  thresholds   = [100, 200, 300]  # USD thresholds
  alert_emails = var.alert_emails
  tags         = local.common_tags
}

