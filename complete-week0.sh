#!/bin/bash
# Week 0 Completion Script
# This script helps you complete Week 0 step by step

set -e

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo "=========================================="
echo "Week 0 Completion Script"
echo "=========================================="
echo ""

# Check prerequisites
echo "Checking prerequisites..."
MISSING=0

if ! command -v kubectl &> /dev/null; then
    echo -e "${RED}❌ kubectl not found${NC}"
    MISSING=1
fi

if ! command -v helm &> /dev/null; then
    echo -e "${RED}❌ helm not found${NC}"
    MISSING=1
fi

if ! command -v aws &> /dev/null; then
    echo -e "${RED}❌ aws CLI not found${NC}"
    MISSING=1
fi

if [ $MISSING -eq 1 ]; then
    echo -e "${RED}Please install missing tools and try again${NC}"
    exit 1
fi

echo -e "${GREEN}✅ All prerequisites met${NC}"
echo ""

# Get cluster info
cd terraform/environments/sandbox 2>/dev/null || {
    echo -e "${RED}❌ terraform/environments/sandbox not found${NC}"
    exit 1
}

CLUSTER_NAME=$(terraform output -raw cluster_name 2>/dev/null || echo "devops-sandbox-cluster")
REGION=$(terraform output -raw aws_region 2>/dev/null || echo "us-east-1")

echo "Cluster: $CLUSTER_NAME"
echo "Region: $REGION"
echo ""

# Step 1: Fix kubectl
echo -e "${BLUE}Step 1: Configuring kubectl...${NC}"
aws eks update-kubeconfig --region "$REGION" --name "$CLUSTER_NAME"
if kubectl get nodes &> /dev/null; then
    echo -e "${GREEN}✅ kubectl configured${NC}"
else
    echo -e "${RED}❌ kubectl configuration failed${NC}"
    exit 1
fi
echo ""

# Step 2: Check storage classes
echo -e "${BLUE}Step 2: Checking storage classes...${NC}"
kubectl get storageclass
echo ""

# Step 3: Check current pods
echo -e "${BLUE}Step 3: Current pod status...${NC}"
kubectl get pods -n base-services
echo ""

# Step 4: Check Vault
echo -e "${BLUE}Step 4: Checking Vault...${NC}"
VAULT_STATUS=$(kubectl get pod vault-0 -n base-services -o jsonpath='{.status.phase}' 2>/dev/null || echo "NotFound")
if [ "$VAULT_STATUS" = "Running" ]; then
    echo -e "${GREEN}✅ Vault is running${NC}"
elif [ "$VAULT_STATUS" = "Pending" ]; then
    echo -e "${YELLOW}⚠️  Vault is pending - checking why...${NC}"
    kubectl describe pod vault-0 -n base-services | grep -A 5 "Events:" || true
    echo ""
    echo "Common fixes:"
    echo "1. Check PVC: kubectl get pvc -n base-services"
    echo "2. Check node resources: kubectl describe nodes | grep -A 5 'Allocated resources'"
    echo "3. Fix storage class if needed"
else
    echo -e "${YELLOW}⚠️  Vault not found${NC}"
fi
echo ""

# Menu
echo "=========================================="
echo "What would you like to do?"
echo "=========================================="
echo "1. Deploy Prometheus + Grafana"
echo "2. Deploy ArgoCD"
echo "3. Deploy Jenkins"
echo "4. Install Karpenter"
echo "5. Apply Network Policies"
echo "6. Initialize Vault"
echo "7. Run all steps (recommended)"
echo "8. Exit"
echo ""

read -p "Enter choice [1-8]: " choice

case $choice in
    1)
        echo "Deploying Prometheus + Grafana..."
        helm upgrade --install prometheus prometheus-community/kube-prometheus-stack \
          --version 56.8.0 \
          --namespace base-services \
          --create-namespace \
          --values ../../modules/base-services/helm-values/prometheus-values.yaml \
          --wait --timeout 15m
        ;;
    2)
        echo "Deploying ArgoCD..."
        helm upgrade --install argocd argo/argo-cd \
          --version 7.6.8 \
          --namespace base-services \
          --values ../../modules/base-services/helm-values/argocd-values.yaml \
          --wait --timeout 15m
        echo ""
        echo "ArgoCD Admin Password:"
        kubectl -n base-services get secret argocd-initial-admin-secret \
          -o jsonpath="{.data.password}" | base64 -d && echo
        ;;
    3)
        echo "Deploying Jenkins..."
        helm upgrade --install jenkins jenkins/jenkins \
          --version 5.1.10 \
          --namespace base-services \
          --values ../../modules/base-services/helm-values/jenkins-values.yaml \
          --wait --timeout 15m
        echo ""
        echo "Jenkins Admin Password:"
        kubectl exec -n base-services jenkins-0 \
          -- cat /run/secrets/additional/chart-admin-password
        ;;
    4)
        echo "Installing Karpenter..."
        KARPENTER_ROLE_ARN=$(terraform output -raw karpenter_controller_role_arn)
        INSTANCE_PROFILE=$(terraform output -raw karpenter_instance_profile_name)
        QUEUE_NAME=$(terraform output -raw karpenter_queue_name)
        
        helm upgrade --install karpenter oci://public.ecr.aws/karpenter/karpenter \
          --version v0.37.0 \
          --namespace base-services \
          --create-namespace \
          --set serviceAccount.annotations."eks\.amazonaws\.com/role-arn"="$KARPENTER_ROLE_ARN" \
          --set settings.clusterName="$CLUSTER_NAME" \
          --set settings.defaultInstanceProfile="$INSTANCE_PROFILE" \
          --set settings.interruptionQueue="$QUEUE_NAME" \
          --wait --timeout 10m
        
        cd ../../..
        kubectl apply -f kubernetes-manifests/karpenter/ec2nodeclass.yaml
        kubectl apply -f kubernetes-manifests/karpenter/nodepool.yaml
        ;;
    5)
        echo "Applying Network Policies..."
        cd ../../..
        kubectl apply -f kubernetes-manifests/network-policies/deny-all-ingress.yaml
        kubectl get netpol -n base-services
        ;;
    6)
        echo "Initializing Vault..."
        echo "This will initialize Vault and generate unseal keys."
        echo "IMPORTANT: Save the unseal keys and root token!"
        read -p "Continue? [y/N]: " confirm
        if [ "$confirm" = "y" ] || [ "$confirm" = "Y" ]; then
            kubectl exec -n base-services vault-0 -- vault operator init
            echo ""
            echo "Now unseal Vault with 3 keys (run this 3 times with different keys):"
            echo "kubectl exec -n base-services vault-0 -- vault operator unseal <key>"
        fi
        ;;
    7)
        echo "Running all steps..."
        echo ""
        echo "Step 1: Prometheus + Grafana..."
        helm upgrade --install prometheus prometheus-community/kube-prometheus-stack \
          --version 56.8.0 \
          --namespace base-services \
          --create-namespace \
          --values ../../modules/base-services/helm-values/prometheus-values.yaml \
          --wait --timeout 15m || echo "⚠️  Prometheus install had issues"
        
        echo ""
        echo "Step 2: ArgoCD..."
        helm upgrade --install argocd argo/argo-cd \
          --version 7.6.8 \
          --namespace base-services \
          --values ../../modules/base-services/helm-values/argocd-values.yaml \
          --wait --timeout 15m || echo "⚠️  ArgoCD install had issues"
        
        echo ""
        echo "Step 3: Jenkins..."
        helm upgrade --install jenkins jenkins/jenkins \
          --version 5.1.10 \
          --namespace base-services \
          --values ../../modules/base-services/helm-values/jenkins-values.yaml \
          --wait --timeout 15m || echo "⚠️  Jenkins install had issues"
        
        echo ""
        echo "Step 4: Karpenter..."
        KARPENTER_ROLE_ARN=$(terraform output -raw karpenter_controller_role_arn)
        INSTANCE_PROFILE=$(terraform output -raw karpenter_instance_profile_name)
        QUEUE_NAME=$(terraform output -raw karpenter_queue_name)
        
        helm upgrade --install karpenter oci://public.ecr.aws/karpenter/karpenter \
          --version v0.37.0 \
          --namespace base-services \
          --create-namespace \
          --set serviceAccount.annotations."eks\.amazonaws\.com/role-arn"="$KARPENTER_ROLE_ARN" \
          --set settings.clusterName="$CLUSTER_NAME" \
          --set settings.defaultInstanceProfile="$INSTANCE_PROFILE" \
          --set settings.interruptionQueue="$QUEUE_NAME" \
          --wait --timeout 10m || echo "⚠️  Karpenter install had issues"
        
        cd ../../..
        kubectl apply -f kubernetes-manifests/karpenter/ec2nodeclass.yaml
        kubectl apply -f kubernetes-manifests/karpenter/nodepool.yaml
        
        echo ""
        echo "Step 5: Network Policies..."
        kubectl apply -f kubernetes-manifests/network-policies/deny-all-ingress.yaml
        
        echo ""
        echo "=========================================="
        echo -e "${GREEN}✅ All services deployed!${NC}"
        echo "=========================================="
        echo ""
        echo "Next steps:"
        echo "1. Initialize Vault (see Step 6 in menu)"
        echo "2. Get service passwords (see WEEK0_COMPLETE_GUIDE.md)"
        echo "3. Configure services"
        echo "4. Run verification: ./scripts/verify-week0.sh"
        ;;
    8)
        echo "Exiting..."
        exit 0
        ;;
    *)
        echo "Invalid choice"
        exit 1
        ;;
esac

echo ""
echo -e "${GREEN}✅ Done!${NC}"

