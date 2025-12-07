#!/bin/bash
# Quick Start Script - Turns on the project and gets it ready for fixing
# Usage: ./start-project.sh

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TERRAFORM_DIR="$SCRIPT_DIR/terraform/environments/sandbox"

echo "🚀 Starting DevOps Sandbox Project"
echo "==================================="
echo ""

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[0;34m'
NC='\033[0m'

# Step 1: Check prerequisites
echo -e "${BLUE}📋 Step 1: Checking prerequisites...${NC}"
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

# Step 2: Verify AWS credentials
echo ""
echo -e "${BLUE}🔐 Step 2: Verifying AWS credentials...${NC}"
if ! aws sts get-caller-identity &> /dev/null; then
    echo -e "${RED}❌ AWS credentials not configured${NC}"
    echo "Run: aws configure"
    exit 1
fi

AWS_ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
AWS_USER=$(aws sts get-caller-identity --query Arn --output text)
echo -e "${GREEN}✅ AWS credentials verified${NC}"
echo "   Account: $AWS_ACCOUNT"
echo "   User: $AWS_USER"

# Step 3: Check configuration
echo ""
echo -e "${BLUE}📝 Step 3: Checking configuration...${NC}"
cd "$TERRAFORM_DIR"

if [ ! -f "terraform.tfvars" ]; then
    echo -e "${YELLOW}⚠️  terraform.tfvars not found${NC}"
    echo "Run: ./configure.sh to create configuration"
    exit 1
fi
echo -e "${GREEN}✅ terraform.tfvars exists${NC}"

# Step 4: Initialize Terraform
echo ""
echo -e "${BLUE}🔧 Step 4: Initializing Terraform...${NC}"
if terraform init &> /dev/null; then
    echo -e "${GREEN}✅ Terraform initialized${NC}"
else
    echo -e "${YELLOW}⚠️  Terraform init had issues, but continuing...${NC}"
    terraform init
fi

# Step 5: Check if infrastructure exists
echo ""
echo -e "${BLUE}🔍 Step 5: Checking existing infrastructure...${NC}"
REGION=$(grep -E "^aws_region" terraform.tfvars | cut -d'"' -f2 || echo "us-east-1")

# Check for EKS clusters
CLUSTERS=$(aws eks list-clusters --region "$REGION" --query 'clusters' --output text 2>/dev/null || echo "")
if [ -n "$CLUSTERS" ] && [ "$CLUSTERS" != "None" ]; then
    echo -e "${GREEN}✅ Found EKS cluster(s): $CLUSTERS${NC}"
    
    # Get cluster name from terraform if possible, or use first cluster
    CLUSTER_NAME=$(terraform output -raw cluster_name 2>/dev/null || echo "$(echo $CLUSTERS | cut -d' ' -f1)")
    
    # Configure kubectl
    echo ""
    echo -e "${BLUE}☸️  Step 6: Configuring kubectl...${NC}"
    if aws eks update-kubeconfig --region "$REGION" --name "$CLUSTER_NAME" &> /dev/null; then
        echo -e "${GREEN}✅ kubectl configured for cluster: $CLUSTER_NAME${NC}"
        
        # Check cluster connectivity
        if kubectl cluster-info &> /dev/null; then
            echo -e "${GREEN}✅ Cluster is accessible${NC}"
            
            # Show cluster status
            echo ""
            echo -e "${BLUE}📊 Cluster Status:${NC}"
            kubectl get nodes
            echo ""
            kubectl get namespaces
        else
            echo -e "${YELLOW}⚠️  Cluster exists but may not be fully ready${NC}"
        fi
    else
        echo -e "${YELLOW}⚠️  Could not configure kubectl (cluster may still be starting)${NC}"
    fi
else
    echo -e "${YELLOW}⚠️  No EKS clusters found${NC}"
    echo ""
    echo -e "${BLUE}📊 Step 6: Checking Terraform state...${NC}"
    
    # Check terraform state
    if terraform show 2>/dev/null | grep -q "resource"; then
        echo -e "${GREEN}✅ Terraform state has resources${NC}"
        echo "   Run: terraform plan to see what needs to be created/updated"
    else
        echo -e "${YELLOW}⚠️  No infrastructure deployed yet${NC}"
        echo ""
        echo -e "${BLUE}🚀 To deploy infrastructure, run:${NC}"
        echo "   cd terraform/environments/sandbox"
        echo "   terraform plan"
        echo "   terraform apply"
        echo ""
        echo "   Or use the setup script:"
        echo "   ./setup.sh"
    fi
fi

# Step 7: Summary
echo ""
echo "=========================================="
echo -e "${GREEN}✅ Project Status Check Complete!${NC}"
echo "=========================================="
echo ""
echo "📋 Next Steps:"
echo ""
if [ -n "$CLUSTERS" ] && [ "$CLUSTERS" != "None" ]; then
    echo "1. Check services: kubectl get pods -A"
    echo "2. Check specific namespace: kubectl get pods -n base-services"
    echo "3. View logs: kubectl logs -n base-services <pod-name>"
    echo "4. Port-forward services:"
    echo "   - ArgoCD: kubectl port-forward svc/argocd-server -n base-services 8080:443"
    echo "   - Grafana: kubectl port-forward svc/prometheus-grafana -n base-services 3000:80"
else
    echo "1. Deploy infrastructure:"
    echo "   cd terraform/environments/sandbox"
    echo "   terraform plan"
    echo "   terraform apply"
    echo ""
    echo "2. Or use setup script: ./setup.sh"
fi
echo ""
echo "📚 Documentation:"
echo "   - ERRORS_AND_FIXES.md - Known issues and fixes"
echo "   - WEEK0_ASSESSMENT.md - Project assessment"
echo ""
echo "=========================================="

