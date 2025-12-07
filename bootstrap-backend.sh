#!/bin/bash
# Bootstrap Script - Creates S3 backend and DynamoDB table for Terraform state
# Run this FIRST before deploying infrastructure
# Usage: ./bootstrap-backend.sh

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BOOTSTRAP_DIR="$SCRIPT_DIR/terraform/bootstrap"
ENV_DIR="$SCRIPT_DIR/terraform/environments/sandbox"

echo "🚀 Bootstrap Terraform Backend"
echo "=============================="
echo ""
echo "This script creates the S3 bucket and DynamoDB table needed for Terraform state."
echo ""

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[0;34m'
NC='\033[0m'

# Step 1: Check prerequisites
echo -e "${BLUE}📋 Step 1: Checking prerequisites...${NC}"
if ! command -v aws &> /dev/null; then
    echo -e "${RED}❌ AWS CLI not found${NC}"
    exit 1
fi
if ! command -v terraform &> /dev/null; then
    echo -e "${RED}❌ Terraform not found${NC}"
    exit 1
fi
echo -e "${GREEN}✅ Prerequisites met${NC}"

# Step 2: Verify AWS credentials
echo ""
echo -e "${BLUE}🔐 Step 2: Verifying AWS credentials...${NC}"
if ! aws sts get-caller-identity &> /dev/null; then
    echo -e "${RED}❌ AWS credentials not configured${NC}"
    exit 1
fi
echo -e "${GREEN}✅ AWS credentials verified${NC}"

# Step 3: Check if backend resources already exist
echo ""
echo -e "${BLUE}🔍 Step 3: Checking if backend resources exist...${NC}"
BUCKET_NAME="devops-tfstate"
TABLE_NAME="devops-tfstate-lock"
REGION="us-east-1"

# Check S3 bucket
if aws s3api head-bucket --bucket "$BUCKET_NAME" 2>&1 | grep -q "404\|NoSuchBucket"; then
    BUCKET_EXISTS=false
else
    BUCKET_EXISTS=true
    echo -e "${GREEN}✅ S3 bucket '$BUCKET_NAME' already exists${NC}"
fi

# Check DynamoDB table
if aws dynamodb describe-table --table-name "$TABLE_NAME" --region "$REGION" 2>&1 | grep -q "ResourceNotFoundException"; then
    TABLE_EXISTS=false
else
    TABLE_EXISTS=true
    echo -e "${GREEN}✅ DynamoDB table '$TABLE_NAME' already exists${NC}"
fi

if [ "$BUCKET_EXISTS" = true ] && [ "$TABLE_EXISTS" = true ]; then
    echo ""
    echo -e "${GREEN}✅ Backend resources already exist!${NC}"
    echo ""
    echo "You can proceed to deploy infrastructure:"
    echo "  cd terraform/environments/sandbox"
    echo "  terraform init"
    echo "  terraform plan"
    echo "  terraform apply"
    exit 0
fi

# Step 4: Create bootstrap terraform.tfvars if needed
echo ""
echo -e "${BLUE}📝 Step 4: Setting up bootstrap configuration...${NC}"
cd "$BOOTSTRAP_DIR"

if [ ! -f "terraform.tfvars" ]; then
    echo "Creating terraform.tfvars from example..."
    
    # Try to get owner name from environment config
    OWNER_NAME="silver"
    if [ -f "$ENV_DIR/terraform.tfvars" ]; then
        ENV_OWNER=$(grep "owner_name" "$ENV_DIR/terraform.tfvars" | cut -d'"' -f2 2>/dev/null || echo "")
        if [ -n "$ENV_OWNER" ]; then
            OWNER_NAME="$ENV_OWNER"
        fi
    fi
    
    cat > terraform.tfvars <<EOF
aws_region = "$REGION"
owner_name = "$OWNER_NAME"

state_bucket_name = "$BUCKET_NAME"
state_lock_table_name = "$TABLE_NAME"

additional_tags = {
  ManagedBy = "Terraform"
}
EOF
    
    echo -e "${GREEN}✅ Created terraform.tfvars${NC}"
    echo ""
    echo "Configuration:"
    cat terraform.tfvars
    echo ""
else
    echo -e "${GREEN}✅ terraform.tfvars already exists${NC}"
fi

# Step 5: Initialize Terraform
echo ""
echo -e "${BLUE}🔧 Step 5: Initializing Terraform...${NC}"
terraform init

# Step 6: Plan
echo ""
echo -e "${BLUE}📊 Step 6: Planning backend resources...${NC}"
terraform plan -out=bootstrap.tfplan

echo ""
echo -e "${YELLOW}Review the plan above.${NC}"
read -p "Create backend resources? (yes/no): " CONFIRM

if [ "$CONFIRM" != "yes" ]; then
    echo "Aborted."
    exit 0
fi

# Step 7: Apply
echo ""
echo -e "${BLUE}🚀 Step 7: Creating backend resources...${NC}"
terraform apply bootstrap.tfplan

# Step 8: Show outputs
echo ""
echo "=========================================="
echo -e "${GREEN}✅ Bootstrap Complete!${NC}"
echo "=========================================="
echo ""
terraform output

echo ""
echo "=========================================="
echo -e "${GREEN}🎉 Backend resources created!${NC}"
echo "=========================================="
echo ""
echo "Next steps:"
echo "1. Update backend configuration in terraform/environments/sandbox/main.tf"
echo "2. Run: cd terraform/environments/sandbox"
echo "3. Run: terraform init -migrate-state"
echo "4. Run: terraform plan && terraform apply"
echo ""

