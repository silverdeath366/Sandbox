# Base Services Module
# Deploys ArgoCD, Vault, Prometheus, Grafana, Jenkins, and NGINX Ingress into EKS

terraform {
  required_version = ">= 1.5.0"
  
  required_providers {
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
    null = {
      source  = "hashicorp/null"
      version = "~> 3.2"
    }
  }
}

# Create base-services namespace
resource "kubernetes_namespace" "base_services" {
  metadata {
    name = "base-services"
    labels = {
      name = "base-services"
    }
  }
}

# Resource Quota for base-services namespace
resource "kubernetes_resource_quota" "base_services" {
  metadata {
    name      = "base-services-quota"
    namespace = kubernetes_namespace.base_services.metadata[0].name
  }
  spec {
    hard = {
      "requests.cpu"    = "8"
      "requests.memory" = "16Gi"
      "limits.cpu"      = "16"
      "limits.memory"   = "32Gi"
    }
  }
}

# Note: Helm repositories are managed automatically by Terraform Helm provider
# when using repository URLs directly. No need to pre-add repositories.

# Wait for cluster nodes to be ready before installing services
resource "null_resource" "wait_for_nodes" {
  provisioner "local-exec" {
    command = <<-EOT
      set -e
      echo "Waiting for EKS nodes..."
      
      # Get cluster name and region from variables
      CLUSTER_NAME="${var.cluster_name}"
      REGION="${var.aws_region}"
      
      # Configure kubectl if not already configured
      if ! kubectl cluster-info &>/dev/null; then
        echo "Configuring kubectl..."
        aws eks update-kubeconfig --region "$REGION" --name "$CLUSTER_NAME" || true
        sleep 5
      fi
      
      # Wait for at least one node to be Ready (max 10 minutes = 60 attempts * 10 seconds)
      MAX_ATTEMPTS=60
      ATTEMPT=0
      while [ $ATTEMPT -lt $MAX_ATTEMPTS ]; do
        ATTEMPT=$((ATTEMPT + 1))
        READY_NODES=$(kubectl get nodes --no-headers 2>/dev/null | grep -c " Ready " || echo "0")
        if [ "$READY_NODES" -gt 0 ]; then
          echo "✅ Found $READY_NODES ready node(s)"
          kubectl get nodes
          exit 0
        fi
        echo "Waiting for nodes... (attempt $ATTEMPT/$MAX_ATTEMPTS)"
        sleep 10
      done
      
      echo "⚠️  Timeout waiting for nodes, but continuing..."
      kubectl get nodes || echo "kubectl check failed"
    EOT
    interpreter = ["bash", "-c"]
  }

  depends_on = [kubernetes_namespace.base_services]
  
  # Trigger recreation if cluster name changes
  triggers = {
    cluster_name = var.cluster_name
    region       = var.aws_region
  }
}

# EBS CSI Driver Service Account with IAM Role Annotation
resource "kubernetes_service_account" "ebs_csi_controller" {
  metadata {
    name      = "ebs-csi-controller-sa"
    namespace = "kube-system"
    annotations = {
      "eks.amazonaws.com/role-arn" = var.ebs_csi_driver_role_arn
    }
  }

  depends_on = [null_resource.wait_for_nodes]
}

# StorageClass gp2-immediate for immediate volume binding
# Using kubectl provider since kubernetes_manifest requires kubectl provider
resource "kubectl_manifest" "gp2_immediate_storageclass" {
  yaml_body = <<YAML
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: gp2-immediate
provisioner: ebs.csi.aws.com
volumeBindingMode: Immediate
reclaimPolicy: Retain
parameters:
  type: gp2
YAML

  depends_on = [
    null_resource.wait_for_nodes,
    kubernetes_service_account.ebs_csi_controller
  ]
}

# EBS CSI Driver - MUST be installed before Vault (which needs persistent volumes)
resource "helm_release" "ebs_csi_driver" {
  name       = "aws-ebs-csi-driver"
  repository = "https://kubernetes-sigs.github.io/aws-ebs-csi-driver"
  chart      = "aws-ebs-csi-driver"
  version    = "2.30.0"
  namespace  = "kube-system"

  values = [
    file("${path.module}/helm-values/ebs-csi-driver-values.yaml")
  ]

  depends_on = [
    null_resource.wait_for_nodes,
    kubernetes_service_account.ebs_csi_controller,
    kubectl_manifest.gp2_immediate_storageclass
  ]
  
  timeout      = 600  # 10 minutes
  wait         = true  # Wait for pods to be ready since Vault depends on this
  atomic       = false
  force_update = true
}

# Prometheus + Grafana (kube-prometheus-stack) - TEMPORARILY DISABLED due to timeouts
# Uncomment after cluster is stable and resources are available
# resource "helm_release" "prometheus" {
#   name       = "prometheus"
#   repository = "https://prometheus-community.github.io/helm-charts"
#   chart      = "kube-prometheus-stack"
#   version    = "56.8.0"
#   namespace  = kubernetes_namespace.base_services.metadata[0].name
#
#   values = [
#     file("${path.module}/helm-values/prometheus-values.yaml")
#   ]
#
#   depends_on = [
#     kubernetes_namespace.base_services,
#     null_resource.wait_for_nodes
#   ]
#
#   timeout      = 900
#   wait         = false
#   atomic       = false
#   force_update = true
# }

# NGINX Ingress Controller
resource "helm_release" "nginx_ingress" {
  name       = "nginx-ingress"
  repository = "https://kubernetes.github.io/ingress-nginx"
  chart      = "ingress-nginx"
  version    = "4.8.3"
  namespace  = kubernetes_namespace.base_services.metadata[0].name

  values = [
    file("${path.module}/helm-values/nginx-ingress-values.yaml")
  ]

  depends_on = [
    kubernetes_namespace.base_services,
    null_resource.wait_for_nodes
  ]
  
  timeout      = 1800  # 30 minutes - very long timeout
  wait         = false  # Don't wait for pods
  atomic       = false  # Don't rollback
  force_update = true
}

# ArgoCD - TEMPORARILY DISABLED due to timeouts
# Uncomment after cluster is stable
# resource "helm_release" "argocd" {
#   name       = "argocd"
#   repository = "https://argoproj.github.io/argo-helm"
#   chart      = "argo-cd"
#   version    = "7.6.8"
#   namespace  = kubernetes_namespace.base_services.metadata[0].name
#
#   values = [
#     file("${path.module}/helm-values/argocd-values.yaml")
#   ]
#
#   depends_on = [
#     kubernetes_namespace.base_services,
#     null_resource.wait_for_nodes
#   ]
#
#   timeout      = 900
#   wait         = false
#   atomic       = false
#   force_update = true
# }

# Vault Service Account with IAM Role Annotation (IRSA)
resource "kubernetes_service_account" "vault" {
  metadata {
    name      = "vault"
    namespace = kubernetes_namespace.base_services.metadata[0].name
    annotations = {
      "eks.amazonaws.com/role-arn" = var.vault_iam_role_arn
    }
  }

  depends_on = [
    kubernetes_namespace.base_services,
    null_resource.wait_for_nodes
  ]
}

# Vault
resource "helm_release" "vault" {
  name       = "vault"
  repository = "https://helm.releases.hashicorp.com"
  chart      = "vault"
  version    = "0.24.1"
  namespace  = kubernetes_namespace.base_services.metadata[0].name

  values = [
    templatefile("${path.module}/helm-values/vault-values-s3.yaml.tpl", {
      vault_s3_bucket  = var.vault_storage_bucket
      vault_s3_region  = var.vault_storage_region
      vault_kms_key_id = var.vault_kms_key_id
    })
  ]

  depends_on = [
    kubernetes_namespace.base_services,
    null_resource.wait_for_nodes,
    kubernetes_service_account.vault  # Vault no longer needs EBS CSI driver (using S3)
  ]
  
  timeout      = 1800  # 30 minutes - very long timeout
  wait         = false  # Don't wait for pods
  atomic       = false  # Don't rollback
  force_update = true
}

# (Prometheus moved above - installs first for CRDs)

# Jenkins - TEMPORARILY DISABLED due to timeouts
# Uncomment after cluster is stable
# resource "helm_release" "jenkins" {
#   name       = "jenkins"
#   repository = "https://charts.jenkins.io"
#   chart      = "jenkins"
#   version    = "5.1.10"
#   namespace  = kubernetes_namespace.base_services.metadata[0].name
#
#   values = [
#     file("${path.module}/helm-values/jenkins-values.yaml")
#   ]
#
#   depends_on = [
#     kubernetes_namespace.base_services,
#     null_resource.wait_for_nodes
#   ]
#
#   timeout      = 900
#   wait         = false
#   atomic       = false
#   force_update = true
# }

# Karpenter (OCI chart from ECR) - Commented out due to chart path issues
# Can be installed manually later or fixed when correct OCI path is confirmed
# Install Karpenter manually after cluster is ready:
#   helm install karpenter oci://public.ecr.aws/karpenter/karpenter --version v0.37.0 -n base-services \
#     --set serviceAccount.annotations."eks\.amazonaws\.com/role-arn"=$KARPENTER_ROLE_ARN \
#     --set settings.clusterName=$CLUSTER_NAME \
#     --set settings.defaultInstanceProfile=$INSTANCE_PROFILE \
#     --set settings.interruptionQueue=$QUEUE_NAME
#
# resource "helm_release" "karpenter" {
#   name       = "karpenter"
#   repository = "oci://public.ecr.aws/karpenter"
#   chart      = "karpenter"
#   version    = "v0.37.0"
#   namespace  = kubernetes_namespace.base_services.metadata[0].name
#
#   set {
#     name  = "serviceAccount.annotations.eks\\.amazonaws\\.com/role-arn"
#     value = var.karpenter_controller_role_arn
#   }
#
#   set {
#     name  = "settings.clusterName"
#     value = var.cluster_name
#   }
#
#   set {
#     name  = "settings.defaultInstanceProfile"
#     value = var.karpenter_instance_profile_name
#   }
#
#   set {
#     name  = "settings.interruptionQueue"
#     value = var.karpenter_queue_name
#   }
#
#   depends_on = [kubernetes_namespace.base_services]
# }

# Note: Karpenter NodePool and EC2NodeClass should be created separately
# See kubernetes-manifests/karpenter/ for manifest files
