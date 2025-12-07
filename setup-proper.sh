#!/bin/bash
# Proper Setup Script - Uses Terraform for everything, including backend
# Usage: ./setup-proper.sh

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BOOTSTRAP_DIR="$SCRIPT_DIR/terraform/bootstrap"
ENV_DIR="$SCRIPT_DIR/terraform/environments/sandbox"

echo "🚀 DevOps Sandbox - Proper Setup (Infrastructure as Code)"
echo "=========================================================="
echo ""

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

# Step 1: Check prerequisites
echo "📋 Step 1: Checking prerequisites..."
MISSING_TOOLS=0

for tool in aws terraform kubectl helm; do
    if command -v $tool &> /dev/null; then
        echo -e "${GREEN}✅ $tool installed${NC}"
    else
        echo -e "${RED}❌ $tool not found${NC}"
        MISSING_TOOLS=1
    fi
done

if [ $MISSING_TOOLS -eq 1 ]; then
    echo -e "${RED}Please install missing tools and try again${NC}"
    exit 1
fi

# Verify AWS credentials
echo ""
echo "🔐 Verifying AWS credentials..."
if ! aws sts get-caller-identity &> /dev/null; then
    echo -e "${RED}❌ AWS credentials not configured${NC}"
    exit 1
fi
echo -e "${GREEN}✅ AWS credentials verified${NC}"

# Step 2: Check billing alerts
echo ""
echo "💰 Step 2: Checking billing alerts..."
echo -e "${YELLOW}⚠️  Please enable billing alerts in AWS Console:${NC}"
echo "   https://console.aws.amazon.com/billing/home#/preferences"
read -p "Press Enter once billing alerts are enabled..."

# Step 3: Bootstrap Backend (using Terraform)
echo ""
echo "🗄️  Step 3: Bootstrapping Terraform backend (using Terraform)..."
cd "$BOOTSTRAP_DIR"

# Check if bootstrap terraform.tfvars exists
if [ ! -f "terraform.tfvars" ]; then
    echo "   Creating bootstrap terraform.tfvars..."
    cp terraform.tfvars.example terraform.tfvars
    
    # Read owner name from environment config if available
    if [ -f "$ENV_DIR/terraform.tfvars" ]; then
        OWNER_NAME=$(grep "owner_name" "$ENV_DIR/terraform.tfvars" | cut -d'"' -f2)
        AWS_REGION=$(grep "aws_region" "$ENV_DIR/terraform.tfvars" | cut -d'"' -f2)
        
        if [ -n "$OWNER_NAME" ]; then
            sed -i "s/yourname/$OWNER_NAME/g" terraform.tfvars
        fi
        if [ -n "$AWS_REGION" ]; then
            sed -i "s/us-east-1/$AWS_REGION/g" terraform.tfvars
        fi
    fi
    
    echo -e "${YELLOW}⚠️  Please review and edit terraform.tfvars if needed${NC}"
    read -p "Press Enter to continue..."
fi

# Initialize bootstrap (uses local backend)
echo "   Initializing bootstrap Terraform..."
terraform init

# Plan bootstrap
echo ""
echo "   Planning backend resources..."
terraform plan -out=bootstrap.tfplan

echo ""
read -p "Create backend resources? (yes/no): " CONFIRM
if [ "$CONFIRM" != "yes" ]; then
    echo "Aborted."
    exit 0
fi

# Apply bootstrap
echo ""
echo "   Creating backend resources..."
terraform apply bootstrap.tfplan

echo -e "${GREEN}✅ Backend resources created${NC}"

# Get backend configuration from outputs
BUCKET_ID=$(terraform output -raw state_bucket_id)
TABLE_ID=$(terraform output -raw state_lock_table_id)
AWS_REGION=$(terraform output -raw backend_config | grep -o 'region.*=.*"[^"]*"' | cut -d'"' -f2)

echo ""
echo "   Backend Resources:"
echo "   - S3 Bucket: $BUCKET_ID"
echo "   - DynamoDB Table: $TABLE_ID"
echo "   - Region: $AWS_REGION"

# Step 4: Initialize environment with proper backend
echo ""
echo "🔧 Step 4: Initializing environment with backend..."
cd "$ENV_DIR"

# Update backend in main.tf if needed (it should already be configured)
echo "   Backend is configured in main.tf"

# Initialize with remote backend
echo "   Initializing Terraform..."
terraform init

# Step 5: Plan and Apply Infrastructure
echo ""
echo "📊 Step 5: Planning infrastructure..."
terraform plan -out=tfplan

echo ""
read -p "Apply infrastructure? (yes/no): " CONFIRM
if [ "$CONFIRM" != "yes" ]; then
    echo "Aborted."
    exit 0
fi

# Step 6: Apply
echo ""
echo "🚀 Step 6: Deploying infrastructure (this takes 15-20 minutes)..."
terraform apply tfplan

# Step 7: Configure kubectl
echo ""
echo "☸️  Step 7: Configuring kubectl..."
CLUSTER_NAME=$(terraform output -raw cluster_name)
aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME"
echo -e "${GREEN}✅ kubectl configured${NC}"

# Step 8: Wait for services
echo ""
echo "⏳ Step 8: Waiting for services to start (this takes 10-15 minutes)..."
TIMEOUT=1200
ELAPSED=0
while [ $ELAPSED -lt $TIMEOUT ]; do
    READY_PODS=$(kubectl get pods -n base-services --field-selector=status.phase=Running --no-headers 2>/dev/null | wc -l)
    TOTAL_PODS=$(kubectl get pods -n base-services --no-headers 2>/dev/null | wc -l)
    
    if [ $TOTAL_PODS -gt 0 ]; then
        echo "   Pods: $READY_PODS/$TOTAL_PODS ready..."
        if [ $READY_PODS -eq $TOTAL_PODS ] && [ $TOTAL_PODS -gt 5 ]; then
            echo -e "${GREEN}   ✅ All pods are running!${NC}"
            break
        fi
    fi
    sleep 30
    ELAPSED=$((ELAPSED + 30))
done

# Step 9: Deploy Karpenter configs
echo ""
echo "⚡ Step 9: Deploying Karpenter configuration..."
cd "$SCRIPT_DIR"
sed -i "s/devops-sandbox-cluster/$CLUSTER_NAME/g" kubernetes-manifests/karpenter/ec2nodeclass.yaml
kubectl apply -f kubernetes-manifests/karpenter/ec2nodeclass.yaml
kubectl apply -f kubernetes-manifests/karpenter/nodepool.yaml
echo -e "${GREEN}✅ Karpenter configured${NC}"

# Step 10: Display access information
echo ""
echo "=========================================="
echo -e "${GREEN}🎉 Setup Complete!${NC}"
echo "=========================================="
echo ""
echo "📋 Access Information:"
echo ""
echo "ArgoCD:"
echo "  Password: $(kubectl -n base-services get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" 2>/dev/null | base64 -d || echo "Not ready yet")"
echo "  Port-forward: kubectl port-forward svc/argocd-server -n base-services 8080:443"
echo ""
echo "Grafana:"
echo "  Password: $(kubectl get secret -n base-services prometheus-grafana -o jsonpath="{.data.admin-password}" 2>/dev/null | base64 -d || echo "Not ready yet")"
echo "  Port-forward: kubectl port-forward svc/prometheus-grafana -n base-services 3000:80"
echo ""
echo "=========================================="

