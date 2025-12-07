variable "project_name" {
  description = "Name of the project (e.g., sandbox-production)"
  type        = string
}

variable "oidc_provider_arn" {
  description = "ARN of the OIDC provider for EKS IRSA"
  type        = string
}

variable "oidc_provider_url" {
  description = "URL of the OIDC provider for EKS IRSA"
  type        = string
}

variable "vault_namespace" {
  description = "Kubernetes namespace where Vault is deployed"
  type        = string
  default     = "base-services"
}

variable "tags" {
  description = "Tags to apply to resources"
  type        = map(string)
  default     = {}
}

