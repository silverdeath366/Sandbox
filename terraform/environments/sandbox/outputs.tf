output "vpc_id" {
  description = "ID of the VPC"
  value       = module.vpc.vpc_id
}

output "cluster_name" {
  description = "Name of the EKS cluster"
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "Endpoint for EKS control plane"
  value       = module.eks.cluster_endpoint
}

output "kubectl_config_command" {
  description = "Command to configure kubectl"
  value       = "aws eks update-kubeconfig --region ${var.aws_region} --name ${module.eks.cluster_name}"
}

output "argocd_server_url" {
  description = "ArgoCD server URL"
  value       = "https://argocd.local"  # Update after ingress is configured
}

output "grafana_url" {
  description = "Grafana URL"
  value       = "https://grafana.local"  # Update after ingress is configured
}

output "jenkins_url" {
  description = "Jenkins URL"
  value       = "https://jenkins.local"  # Update after ingress is configured
}

output "billing_alerts_topic_arn" {
  description = "ARN of the SNS topic for billing alerts"
  value       = module.billing_alerts.sns_topic_arn
}

