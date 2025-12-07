#!/bin/bash
# Complete Destroy Script - Destroys everything with one command
# Usage: ./destroy.sh [--full] to also remove S3 backend

set +e  # Don't exit on errors - continue through cleanup

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TERRAFORM_DIR="$SCRIPT_DIR/terraform/environments/sandbox"
REGION="us-east-1"
BUCKET_NAME="devops-tfstate"
DYNAMODB_TABLE="devops-tfstate-lock"
FULL_DESTROY=false

# Check for --full flag
if [ "$1" == "--full" ]; then
    FULL_DESTROY=true
fi

echo "🗑️  DevOps Sandbox - Complete Destroy"
echo "======================================"
echo ""

# Colors
RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
NC='\033[0m'

# Warning
echo -e "${RED}⚠️  WARNING: This will destroy ALL infrastructure!${NC}"
echo ""
echo "This will delete:"
echo "  - EKS Cluster"
echo "  - VPC and all networking"
echo "  - All services (ArgoCD, Jenkins, etc.)"
echo "  - Terraform state"
if [ "$FULL_DESTROY" == "true" ]; then
    echo "  - S3 backend bucket"
    echo "  - DynamoDB lock table"
fi
echo ""
read -p "Type 'yes' to confirm: " CONFIRM

if [ "$CONFIRM" != "yes" ]; then
    echo "Aborted."
    exit 0
fi

# Step 1: Delete Helm releases (manually installed resources)
echo ""
echo "📦 Step 1: Removing Helm releases..."
cd "$SCRIPT_DIR"

# Check if kubectl is configured
if ! kubectl cluster-info &>/dev/null; then
    echo -e "${YELLOW}⚠️  kubectl not configured or cluster not accessible - skipping Kubernetes cleanup${NC}"
    echo "   Will proceed with Terraform destroy only"
else
    # Delete Helm releases
    echo "   Checking for Helm releases..."
    HELM_RELEASES=$(helm list -A -q 2>/dev/null || echo "")
    if [ -n "$HELM_RELEASES" ]; then
        echo "   Found Helm releases, removing..."
        helm uninstall argocd -n base-services 2>/dev/null || true
        helm uninstall prometheus -n base-services 2>/dev/null || true
        helm uninstall jenkins -n base-services 2>/dev/null || true
        helm uninstall karpenter -n base-services 2>/dev/null || true
        helm uninstall nginx-ingress -n base-services 2>/dev/null || true
        helm uninstall vault -n base-services 2>/dev/null || true
        helm uninstall ebs-csi-driver -n kube-system 2>/dev/null || true
        echo -e "${GREEN}✅ Helm releases removed${NC}"
    else
        echo "   No Helm releases found"
    fi
    
    # Step 1b: Delete Karpenter resources
    echo ""
    echo "⚡ Step 1b: Removing Karpenter configuration..."
    kubectl delete nodepool --all --all-namespaces --ignore-not-found=true 2>/dev/null || true
    kubectl delete ec2nodeclass --all --all-namespaces --ignore-not-found=true 2>/dev/null || true
    kubectl delete -f kubernetes-manifests/karpenter/nodepool.yaml --ignore-not-found=true 2>/dev/null || true
    kubectl delete -f kubernetes-manifests/karpenter/ec2nodeclass.yaml --ignore-not-found=true 2>/dev/null || true
    echo -e "${GREEN}✅ Karpenter configs removed${NC}"
    
    # Step 1c: Delete PVCs with Retain policy (if any)
    echo ""
    echo "💾 Step 1c: Removing PVCs..."
    kubectl delete pvc -n base-services --all --ignore-not-found=true 2>/dev/null || true
    echo -e "${GREEN}✅ PVCs removed${NC}"
    
    # Step 1d: Delete other Kubernetes resources
    echo ""
    echo "🔧 Step 1d: Removing other Kubernetes resources..."
    kubectl delete netpol --all -n base-services --ignore-not-found=true 2>/dev/null || true
    kubectl delete storageclass gp2-immediate --ignore-not-found=true 2>/dev/null || true
    echo -e "${GREEN}✅ Kubernetes resources removed${NC}"
fi

# Step 2: Destroy infrastructure with Terraform
echo ""
echo "🗑️  Step 2: Destroying infrastructure with Terraform..."
cd "$TERRAFORM_DIR"

# Check if terraform is initialized
if [ ! -d ".terraform" ]; then
    echo "   Initializing Terraform first..."
    terraform init
fi

# Destroy
echo "   Running terraform destroy (this takes 5-10 minutes)..."
terraform destroy -auto-approve

echo -e "${GREEN}✅ Infrastructure destroyed${NC}"

# Step 3: Optionally remove S3 backend
if [ "$FULL_DESTROY" == "true" ]; then
    echo ""
    echo "🗄️  Step 3: Removing S3 backend resources..."
    
    # Empty S3 bucket first
    echo "   Emptying S3 bucket..."
    aws s3 rm s3://$BUCKET_NAME --recursive --region "$REGION" 2>/dev/null || true
    
    # Delete S3 bucket
    echo "   Deleting S3 bucket..."
    aws s3api delete-bucket --bucket "$BUCKET_NAME" --region "$REGION" 2>/dev/null || echo "   Bucket may not exist or is not empty"
    
    # Delete DynamoDB table
    echo "   Deleting DynamoDB table..."
    aws dynamodb delete-table --table-name "$DYNAMODB_TABLE" --region "$REGION" 2>/dev/null || echo "   Table may not exist"
    
    echo -e "${GREEN}✅ Backend resources removed${NC}"
else
    echo ""
    echo "ℹ️  S3 backend resources kept (use --full flag to remove)"
fi

# Step 4: Clean up local kubectl config
echo ""
echo "🧹 Step 4: Cleaning up kubectl configuration..."
cd "$TERRAFORM_DIR"
CLUSTER_NAME=$(terraform output -raw cluster_name 2>/dev/null || echo "devops-sandbox-cluster")
if [ -n "$CLUSTER_NAME" ] && kubectl config get-contexts 2>/dev/null | grep -q "$CLUSTER_NAME"; then
    CONTEXT_NAME=$(kubectl config get-contexts -o name 2>/dev/null | grep "$CLUSTER_NAME" | head -1 || echo "")
    if [ -n "$CONTEXT_NAME" ]; then
        kubectl config delete-context "$CONTEXT_NAME" 2>/dev/null || true
        echo -e "${GREEN}✅ kubectl context removed${NC}"
    else
        echo "   No matching kubectl context found"
    fi
else
    echo "   No kubectl context found or cluster already destroyed"
fi

echo ""
echo "=========================================="
echo -e "${GREEN}✅ Destroy Complete!${NC}"
echo "=========================================="
echo ""
echo "All infrastructure has been destroyed."
if [ "$FULL_DESTROY" == "true" ]; then
    echo "Backend resources have also been removed."
fi

