#!/bin/bash
# Configuration Script - Collects user information and fills in all config files

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TERRAFORM_DIR="$SCRIPT_DIR/terraform/environments/sandbox"

echo "⚙️  DevOps Sandbox Configuration"
echo "================================"
echo ""
echo "I need some information to configure the project:"
echo ""

# Collect information
echo "1. Your Name (for resource tags):"
read -p "   Enter your name: " OWNER_NAME
if [ -z "$OWNER_NAME" ]; then
    OWNER_NAME="devops-team"
    echo "   Using default: $OWNER_NAME"
fi

echo ""
echo "2. Email Address (for AWS billing alerts):"
read -p "   Enter your email: " ALERT_EMAIL
if [ -z "$ALERT_EMAIL" ]; then
    echo "   ⚠️  Warning: No email provided. Billing alerts won't work."
    ALERT_EMAIL=""
fi

echo ""
echo "3. AWS Region:"
read -p "   Enter AWS region [us-east-1]: " AWS_REGION
if [ -z "$AWS_REGION" ]; then
    AWS_REGION="us-east-1"
fi

echo ""
echo "Configuration Summary:"
echo "  Owner Name: $OWNER_NAME"
echo "  Alert Email: ${ALERT_EMAIL:-'Not set'}"
echo "  AWS Region: $AWS_REGION"
echo ""
read -p "Is this correct? (yes/no): " CONFIRM

if [ "$CONFIRM" != "yes" ]; then
    echo "Aborted. Run ./configure.sh again to reconfigure."
    exit 0
fi

# Create terraform.tfvars
echo ""
echo "📝 Creating terraform.tfvars..."

cat > "$TERRAFORM_DIR/terraform.tfvars" <<EOF
# Auto-generated configuration file
# Generated on: $(date)

aws_region   = "$AWS_REGION"
owner_name   = "$OWNER_NAME"

# VPC Configuration
vpc_cidr          = "10.0.0.0/16"
public_subnet_cidr  = "10.0.1.0/24"
private_subnet_cidr = "10.0.2.0/24"

# EKS Configuration
kubernetes_version = "1.28"
node_instance_types = ["t3.medium"]
node_desired_size  = 1
node_min_size      = 1
node_max_size      = 3
node_disk_size     = 20

# Billing Alerts
EOF

# Add email if provided
if [ -n "$ALERT_EMAIL" ]; then
    echo "alert_emails = [\"$ALERT_EMAIL\"]" >> "$TERRAFORM_DIR/terraform.tfvars"
else
    echo "# alert_emails = []  # Add your email to receive billing alerts" >> "$TERRAFORM_DIR/terraform.tfvars"
fi

cat >> "$TERRAFORM_DIR/terraform.tfvars" <<EOF

# Additional Tags
additional_tags = {
  ManagedBy = "Terraform"
}
EOF

echo "✅ Configuration file created: $TERRAFORM_DIR/terraform.tfvars"
echo ""
echo "📄 Configuration file contents:"
cat "$TERRAFORM_DIR/terraform.tfvars"
echo ""
echo "✅ Configuration complete!"
echo ""
echo "Next step: Run ./setup.sh to deploy the infrastructure"

