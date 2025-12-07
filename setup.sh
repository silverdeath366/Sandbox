#!/bin/bash
# Complete Setup Script - Creates everything with one command
# Usage: ./setup.sh

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TERRAFORM_DIR="$SCRIPT_DIR/terraform/environments/sandbox"
REGION="us-east-1"
BUCKET_NAME="devops-tfstate"
DYNAMODB_TABLE="devops-tfstate-lock"

echo "🚀 DevOps Sandbox - Complete Setup"
echo "===================================="
echo ""

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

# Step 1: Check prerequisites
echo "📋 Step 1: Checking prerequisites..."
MISSING_TOOLS=0

if ! command -v aws &> /dev/null; then
    echo -e "${RED}❌ AWS CLI not found${NC}"
    MISSING_TOOLS=1
else
    echo -e "${GREEN}✅ AWS CLI installed${NC}"
fi

if ! command -v terraform &> /dev/null; then
    echo -e "${RED}❌ Terraform not found${NC}"
    MISSING_TOOLS=1
else
    echo -e "${GREEN}✅ Terraform installed${NC}"
fi

if ! command -v kubectl &> /dev/null; then
    echo -e "${YELLOW}⚠️  kubectl not found (will install later)${NC}"
else
    echo -e "${GREEN}✅ kubectl installed${NC}"
fi

if ! command -v helm &> /dev/null; then
    echo -e "${YELLOW}⚠️  Helm not found (will install later)${NC}"
else
    echo -e "${GREEN}✅ Helm installed${NC}"
fi

if [ $MISSING_TOOLS -eq 1 ]; then
    echo -e "${RED}Please install missing tools and try again${NC}"
    exit 1
fi

# Verify AWS credentials
echo ""
echo "🔐 Verifying AWS credentials..."
if ! aws sts get-caller-identity &> /dev/null; then
    echo -e "${RED}❌ AWS credentials not configured${NC}"
    echo "Run: aws configure"
    exit 1
fi
echo -e "${GREEN}✅ AWS credentials verified${NC}"

# Step 2: Check/Enable billing alerts
echo ""
echo "💰 Step 2: Checking billing alerts..."
echo "⚠️  Please enable billing alerts in AWS Console:"
echo "   https://console.aws.amazon.com/billing/home#/preferences"
echo "   Check: 'Receive Billing Alerts' and Save"
read -p "Press Enter once billing alerts are enabled..."

# Step 3: Create S3 backend resources
echo ""
echo "🗄️  Step 3: Setting up Terraform state backend..."

# Check if S3 bucket exists
BUCKET_EXISTS=$(aws s3api head-bucket --bucket "$BUCKET_NAME" 2>&1 || echo "NOT_EXISTS")

if echo "$BUCKET_EXISTS" | grep -q "404\|NoSuchBucket\|Not Found"; then
    echo "   Creating S3 bucket: $BUCKET_NAME"
    aws s3api create-bucket \
        --bucket "$BUCKET_NAME" \
        --region "$REGION" \
        --output text > /dev/null
    
    sleep 2
    
    aws s3api put-bucket-versioning \
        --bucket "$BUCKET_NAME" \
        --versioning-configuration Status=Enabled \
        --output text > /dev/null
    
    aws s3api put-bucket-encryption \
        --bucket "$BUCKET_NAME" \
        --server-side-encryption-configuration '{
            "Rules": [{
                "ApplyServerSideEncryptionByDefault": {
                    "SSEAlgorithm": "AES256"
                }
            }]
        }' \
        --output text > /dev/null
    
    aws s3api put-public-access-block \
        --bucket "$BUCKET_NAME" \
        --public-access-block-configuration \
        "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true" \
        --output text > /dev/null
    
    echo -e "${GREEN}   ✅ S3 bucket created${NC}"
else
    echo -e "${GREEN}   ✅ S3 bucket already exists${NC}"
fi

# Check if DynamoDB table exists
TABLE_EXISTS=$(aws dynamodb describe-table --table-name "$DYNAMODB_TABLE" --region "$REGION" 2>&1 || echo "NOT_EXISTS")

if echo "$TABLE_EXISTS" | grep -q "ResourceNotFoundException\|NOT_EXISTS"; then
    echo "   Creating DynamoDB table: $DYNAMODB_TABLE"
    aws dynamodb create-table \
        --table-name "$DYNAMODB_TABLE" \
        --attribute-definitions AttributeName=LockID,AttributeType=S \
        --key-schema AttributeName=LockID,KeyType=HASH \
        --provisioned-throughput ReadCapacityUnits=5,WriteCapacityUnits=5 \
        --region "$REGION" \
        --tags Key=Project,Value=week-0 Key=Environment,Value=sandbox Key=ManagedBy,Value=Terraform \
        --output text > /dev/null
    
    echo "   Waiting for table to be active..."
    aws dynamodb wait table-exists --table-name "$DYNAMODB_TABLE" --region "$REGION"
    echo -e "${GREEN}   ✅ DynamoDB table created${NC}"
else
    echo -e "${GREEN}   ✅ DynamoDB table already exists${NC}"
fi

# Step 4: Check/Configure terraform.tfvars
echo ""
echo "📝 Step 4: Checking configuration..."
cd "$TERRAFORM_DIR"

if [ ! -f "terraform.tfvars" ]; then
    echo "   Creating terraform.tfvars from example..."
    cp terraform.tfvars.example terraform.tfvars
    echo ""
    echo -e "${YELLOW}⚠️  IMPORTANT: Please edit terraform.tfvars with your details:${NC}"
    echo "   - owner_name: Your name"
    echo "   - alert_emails: Your email address"
    echo ""
    read -p "Press Enter after editing terraform.tfvars..."
else
    echo -e "${GREEN}   ✅ terraform.tfvars exists${NC}"
fi

# Step 5: Initialize Terraform
echo ""
echo "🔧 Step 5: Initializing Terraform..."
terraform init

# Step 6: Plan
echo ""
echo "📊 Step 6: Running Terraform plan..."
terraform plan -out=tfplan

echo ""
echo -e "${YELLOW}Review the plan above.${NC}"
read -p "Apply this plan? (yes/no): " CONFIRM

if [ "$CONFIRM" != "yes" ]; then
    echo "Aborted."
    exit 0
fi

# Step 7: Apply
echo ""
echo "🚀 Step 7: Deploying infrastructure (this takes 15-20 minutes)..."
terraform apply tfplan

# Step 8: Configure kubectl
echo ""
echo "☸️  Step 8: Configuring kubectl..."
CLUSTER_NAME=$(terraform output -raw cluster_name)
aws eks update-kubeconfig --region "$REGION" --name "$CLUSTER_NAME"
echo -e "${GREEN}✅ kubectl configured${NC}"

# Step 9: Wait for services
echo ""
echo "⏳ Step 9: Waiting for services to start (this takes 10-15 minutes)..."
echo "   Monitoring pods in base-services namespace..."

TIMEOUT=1200  # 20 minutes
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

# Step 10: Deploy Karpenter configs
echo ""
echo "⚡ Step 10: Deploying Karpenter configuration..."
cd "$SCRIPT_DIR"
sed -i "s/devops-sandbox-cluster/$CLUSTER_NAME/g" kubernetes-manifests/karpenter/ec2nodeclass.yaml
kubectl apply -f kubernetes-manifests/karpenter/ec2nodeclass.yaml
kubectl apply -f kubernetes-manifests/karpenter/nodepool.yaml
echo -e "${GREEN}✅ Karpenter configured${NC}"

# Step 11: Display access information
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
echo "  URL: https://localhost:8080"
echo ""
echo "Grafana:"
echo "  Password: $(kubectl get secret -n base-services prometheus-grafana -o jsonpath="{.data.admin-password}" 2>/dev/null | base64 -d || echo "Not ready yet")"
echo "  Port-forward: kubectl port-forward svc/prometheus-grafana -n base-services 3000:80"
echo "  URL: http://localhost:3000"
echo ""
echo "Jenkins:"
echo "  Port-forward: kubectl port-forward svc/jenkins -n base-services 8080:8080"
echo "  URL: http://localhost:8080"
echo ""
echo "=========================================="
echo ""
echo "To destroy everything, run: ./destroy.sh"

