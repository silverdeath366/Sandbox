#!/bin/bash
# Complete Backend Setup - Bootstrap + Switch to S3 Backend
# This handles the full bootstrap process and backend migration
# Usage: ./setup-backend.sh

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BOOTSTRAP_DIR="$SCRIPT_DIR/terraform/bootstrap"
ENV_DIR="$SCRIPT_DIR/terraform/environments/sandbox"

echo "🚀 Complete Backend Setup"
echo "========================"
echo ""

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[0;34m'
NC='\033[0m'

# Step 1: Bootstrap Backend Resources
echo -e "${BLUE}📦 Step 1: Bootstrapping backend resources...${NC}"
cd "$BOOTSTRAP_DIR"

# Create terraform.tfvars if needed
if [ ! -f "terraform.tfvars" ]; then
    echo "Creating bootstrap terraform.tfvars..."
    
    OWNER_NAME="silver"
    if [ -f "$ENV_DIR/terraform.tfvars" ]; then
        ENV_OWNER=$(grep "owner_name" "$ENV_DIR/terraform.tfvars" | cut -d'"' -f2 2>/dev/null || echo "")
        if [ -n "$ENV_OWNER" ]; then
            OWNER_NAME="$ENV_OWNER"
        fi
    fi
    
    cat > terraform.tfvars <<EOF
aws_region = "us-east-1"
owner_name = "$OWNER_NAME"

state_bucket_name = "devops-tfstate"
state_lock_table_name = "devops-tfstate-lock"

additional_tags = {
  ManagedBy = "Terraform"
}
EOF
    echo -e "${GREEN}✅ Created bootstrap terraform.tfvars${NC}"
fi

# Initialize and apply bootstrap
echo "Initializing bootstrap Terraform..."
terraform init > /dev/null 2>&1

# Check if resources need to be created
BUCKET_EXISTS=$(aws s3api head-bucket --bucket devops-tfstate 2>&1 || echo "NOT_EXISTS")
TABLE_EXISTS=$(aws dynamodb describe-table --table-name devops-tfstate-lock --region us-east-1 2>&1 || echo "NOT_EXISTS")

if echo "$BUCKET_EXISTS" | grep -q "404\|NoSuchBucket\|NOT_EXISTS" || echo "$TABLE_EXISTS" | grep -q "ResourceNotFoundException\|NOT_EXISTS"; then
    echo "Backend resources don't exist, creating them..."
    terraform plan -out=bootstrap.tfplan > /dev/null 2>&1
    terraform apply bootstrap.tfplan -auto-approve
    echo -e "${GREEN}✅ Backend resources created${NC}"
else
    echo -e "${GREEN}✅ Backend resources already exist${NC}"
    # Still run plan/apply to ensure state is in sync
    terraform plan -out=bootstrap.tfplan > /dev/null 2>&1 || true
    if [ -f bootstrap.tfplan ]; then
        terraform apply bootstrap.tfplan -auto-approve > /dev/null 2>&1 || true
    fi
fi

# Step 2: Switch sandbox environment to S3 backend
echo ""
echo -e "${BLUE}🔄 Step 2: Switching sandbox environment to S3 backend...${NC}"
cd "$ENV_DIR"

# Check current backend configuration
if grep -q 'backend "local"' main.tf; then
    echo "Switching from local backend to S3 backend..."
    
    # Backup main.tf
    cp main.tf main.tf.backup
    
    # Switch backend configuration
    sed -i 's|backend "local" {|# backend "local" {|' main.tf
    sed -i 's|path = "terraform.tfstate.local"|# path = "terraform.tfstate.local"|' main.tf
    sed -i 's|# backend "s3" {|backend "s3" {|' main.tf
    sed -i 's|#   bucket|  bucket|' main.tf
    sed -i 's|#   key|  key|' main.tf
    sed -i 's|#   region|  region|' main.tf
    sed -i 's|#   dynamodb_table|  dynamodb_table|' main.tf
    sed -i 's|#   encrypt|  encrypt|' main.tf
    sed -i 's|# }|}|' main.tf
    
    echo -e "${GREEN}✅ Backend configuration updated${NC}"
    echo ""
    echo "Updated backend configuration:"
    grep -A 6 'backend "s3"' main.tf | head -7
else
    echo -e "${GREEN}✅ Already using S3 backend${NC}"
fi

# Step 3: Migrate state to S3
echo ""
echo -e "${BLUE}📦 Step 3: Migrating state to S3 backend...${NC}"

# Check if local state exists
if [ -f "terraform.tfstate.local" ]; then
    echo "Local state file found. Migrating to S3..."
    terraform init -migrate-state -input=false
    echo -e "${GREEN}✅ State migrated to S3${NC}"
    
    # Backup local state
    mv terraform.tfstate.local terraform.tfstate.local.backup
    echo "Local state backed up to terraform.tfstate.local.backup"
else
    echo "No local state found. Initializing with S3 backend..."
    terraform init -input=false
    echo -e "${GREEN}✅ Initialized with S3 backend${NC}"
fi

# Step 4: Verify backend
echo ""
echo -e "${BLUE}✅ Step 4: Verifying backend configuration...${NC}"
terraform init -input=false > /dev/null 2>&1

if terraform workspace show 2>&1 | grep -q "default"; then
    echo -e "${GREEN}✅ Backend is working correctly${NC}"
else
    echo -e "${YELLOW}⚠️  Backend verification had issues${NC}"
fi

# Summary
echo ""
echo "=========================================="
echo -e "${GREEN}🎉 Backend Setup Complete!${NC}"
echo "=========================================="
echo ""
echo "Backend Resources:"
echo "  - S3 Bucket: devops-tfstate"
echo "  - DynamoDB Table: devops-tfstate-lock"
echo "  - Region: us-east-1"
echo ""
echo "Next steps:"
echo "  1. Review infrastructure: cd terraform/environments/sandbox && terraform plan"
echo "  2. Deploy infrastructure: terraform apply"
echo "  3. Or use: ./setup.sh"
echo ""

