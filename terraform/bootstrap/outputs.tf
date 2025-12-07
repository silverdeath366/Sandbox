output "state_bucket_id" {
  description = "ID of the S3 bucket for Terraform state"
  value       = module.bootstrap.state_bucket_id
}

output "state_bucket_arn" {
  description = "ARN of the S3 bucket for Terraform state"
  value       = module.bootstrap.state_bucket_arn
}

output "state_lock_table_id" {
  description = "Name of the DynamoDB table for state locking"
  value       = module.bootstrap.state_lock_table_id
}

output "backend_config" {
  description = "Backend configuration for environments"
  value       = module.bootstrap.backend_config
  sensitive   = false
}

output "next_steps" {
  description = "Instructions for next steps"
  value = <<-EOT
    Bootstrap complete! Backend resources created.
    
    Next steps:
    1. The backend is already configured in environments/sandbox/main.tf
    2. Run: cd terraform/environments/sandbox && terraform init
    3. Then run: terraform plan && terraform apply
    
    Backend Resources:
    - S3 Bucket: ${module.bootstrap.state_bucket_id}
    - DynamoDB Table: ${module.bootstrap.state_lock_table_id}
  EOT
}

