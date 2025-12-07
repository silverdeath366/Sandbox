#!/bin/bash
# Vault Migration Script: PVC → S3 + KMS
# This script helps migrate Vault from file storage (PVC) to S3 backend

set -e

echo "========================================="
echo "Vault Migration: PVC → S3 + KMS"
echo "========================================="
echo ""

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Check if we're in the right directory
if [ ! -f "terraform/environments/sandbox/main.tf" ]; then
    echo -e "${RED}Error: Run this script from the project root directory${NC}"
    exit 1
fi

cd terraform/environments/sandbox

# Step 1: Check current state
echo -e "${YELLOW}Step 1: Checking current Vault resources...${NC}"
echo ""

VAULT_IN_STATE=$(terraform state list 2>/dev/null | grep -E "module.base_services.helm_release.vault" || echo "")

if [ -z "$VAULT_IN_STATE" ]; then
    echo -e "${GREEN}✓ Vault not found in Terraform state${NC}"
    echo "   Vault might already be removed or not managed by Terraform"
else
    echo -e "${YELLOW}Found Vault in Terraform state:${NC}"
    echo "   $VAULT_IN_STATE"
fi

# Step 2: Check if Vault pod is running
echo ""
echo -e "${YELLOW}Step 2: Checking if Vault pod is running...${NC}"
VAULT_POD=$(kubectl get pod -n base-services vault-0 2>/dev/null | grep -v NAME || echo "")

if [ -z "$VAULT_POD" ]; then
    echo -e "${GREEN}✓ Vault pod not found (already destroyed or not running)${NC}"
else
    echo -e "${YELLOW}Vault pod found:${NC}"
    echo "$VAULT_POD"
    echo ""
    read -p "Do you want to backup Vault data before destroying? (y/n): " BACKUP_CHOICE
    
    if [ "$BACKUP_CHOICE" = "y" ] || [ "$BACKUP_CHOICE" = "Y" ]; then
        echo ""
        echo -e "${YELLOW}Backing up Vault data...${NC}"
        
        # Create backup directory
        BACKUP_DIR="../.."
        BACKUP_FILE="$BACKUP_DIR/vault-backup-$(date +%Y%m%d-%H%M%S).snap"
        
        # Check if Vault is accessible
        if kubectl exec -n base-services vault-0 -- vault status >/dev/null 2>&1; then
            echo "Creating snapshot..."
            kubectl exec -n base-services vault-0 -- vault operator raft snapshot save /tmp/vault-backup.snap
            kubectl cp base-services/vault-0:/tmp/vault-backup.snap "$BACKUP_FILE"
            echo -e "${GREEN}✓ Backup saved to: $BACKUP_FILE${NC}"
        else
            echo -e "${RED}✗ Vault is not accessible or not initialized${NC}"
        fi
    fi
fi

# Step 3: Ask about destroying Vault
echo ""
echo -e "${YELLOW}Step 3: Destroy Vault in Terraform${NC}"
echo ""
echo "This will destroy ONLY the Vault Helm release resource."
echo "Other resources (EKS, VPC, etc.) will NOT be affected."
echo ""

read -p "Do you want to destroy Vault now? (y/n): " DESTROY_CHOICE

if [ "$DESTROY_CHOICE" = "y" ] || [ "$DESTROY_CHOICE" = "Y" ]; then
    echo ""
    echo -e "${YELLOW}Destroying Vault...${NC}"
    
    # Show plan first
    echo "Showing destroy plan..."
    terraform plan -destroy -target=module.base_services.helm_release.vault
    
    echo ""
    read -p "Continue with destroy? (y/n): " CONFIRM
    
    if [ "$CONFIRM" = "y" ] || [ "$CONFIRM" = "Y" ]; then
        terraform destroy -target=module.base_services.helm_release.vault -auto-approve
        echo -e "${GREEN}✓ Vault destroyed${NC}"
    else
        echo -e "${YELLOW}Destroy cancelled${NC}"
        exit 0
    fi
else
    echo -e "${YELLOW}Skipping destroy${NC}"
fi

# Step 4: Clean up PVC
echo ""
echo -e "${YELLOW}Step 4: Clean up Persistent Volume Claim${NC}"
PVC_EXISTS=$(kubectl get pvc -n base-services data-vault-0 2>/dev/null | grep -v NAME || echo "")

if [ -z "$PVC_EXISTS" ]; then
    echo -e "${GREEN}✓ PVC not found (already deleted)${NC}"
else
    echo "PVC found:"
    kubectl get pvc -n base-services data-vault-0
    echo ""
    read -p "Do you want to delete the PVC? (y/n): " DELETE_PVC
    
    if [ "$DELETE_PVC" = "y" ] || [ "$DELETE_PVC" = "Y" ]; then
        kubectl delete pvc data-vault-0 -n base-services
        echo -e "${GREEN}✓ PVC deleted${NC}"
        
        # Check for PV
        PV_NAME=$(kubectl get pv 2>/dev/null | grep vault | awk '{print $1}' || echo "")
        if [ ! -z "$PV_NAME" ]; then
            echo ""
            echo "Found Persistent Volume: $PV_NAME"
            read -p "Delete the PV as well? (y/n): " DELETE_PV
            if [ "$DELETE_PV" = "y" ] || [ "$DELETE_PV" = "Y" ]; then
                kubectl delete pv "$PV_NAME"
                echo -e "${GREEN}✓ PV deleted${NC}"
            fi
        fi
    fi
fi

# Step 5: Summary
echo ""
echo "========================================="
echo -e "${GREEN}Migration Preparation Complete!${NC}"
echo "========================================="
echo ""
echo "Next steps:"
echo "1. Update Terraform code (I'll help you with this)"
echo "2. Run: terraform init"
echo "3. Run: terraform plan"
echo "4. Run: terraform apply"
echo ""
echo "The new Vault will use:"
echo "  - S3 backend for storage"
echo "  - KMS for auto-unseal"
echo "  - No PVC required"
echo ""

