#!/bin/bash
# Script to manually install Karpenter on EKS
# Usage: ./setup-karpenter.sh <cluster-name> <region>

set -e

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

CLUSTER_NAME=${1:-devops-sandbox-cluster}
REGION=${2:-us-east-1}
NAMESPACE="base-services"

echo "=========================================="
echo "Karpenter Installation Script"
echo "=========================================="
echo ""
echo "Cluster: $CLUSTER_NAME"
echo "Region: $REGION"
echo "Namespace: $NAMESPACE"
echo ""

# Check prerequisites
if ! command -v kubectl &> /dev/null; then
    echo -e "${RED}❌ kubectl not found${NC}"
    exit 1
fi

if ! command -v helm &> /dev/null; then
    echo -e "${RED}❌ helm not found${NC}"
    exit 1
fi

if ! command -v aws &> /dev/null; then
    echo -e "${RED}❌ aws CLI not found${NC}"
    exit 1
fi

# Verify cluster access
echo "1. Verifying cluster access..."
if ! kubectl get nodes &> /dev/null; then
    echo -e "${RED}❌ Cannot access cluster. Run: aws eks update-kubeconfig --region $REGION --name $CLUSTER_NAME${NC}"
    exit 1
fi
echo -e "${GREEN}✅ Cluster access verified${NC}"
echo ""

# Get Karpenter role ARN from Terraform output
echo "2. Getting Karpenter IAM role ARN..."
cd terraform/environments/sandbox 2>/dev/null || {
    echo -e "${YELLOW}⚠️  Terraform directory not found. Please provide Karpenter role ARN manually.${NC}"
    read -p "Enter Karpenter Controller Role ARN: " KARPENTER_ROLE_ARN
}

if [ -z "$KARPENTER_ROLE_ARN" ]; then
    if terraform output karpenter_controller_role_arn &> /dev/null; then
        KARPENTER_ROLE_ARN=$(terraform output -raw karpenter_controller_role_arn)
        echo -e "${GREEN}✅ Found Karpenter role: $KARPENTER_ROLE_ARN${NC}"
    else
        echo -e "${YELLOW}⚠️  Karpenter role not found in Terraform output.${NC}"
        read -p "Enter Karpenter Controller Role ARN: " KARPENTER_ROLE_ARN
    fi
fi

if [ -z "$KARPENTER_ROLE_ARN" ]; then
    echo -e "${RED}❌ Karpenter role ARN is required${NC}"
    exit 1
fi
echo ""

# Get instance profile name
echo "3. Getting Karpenter instance profile name..."
if [ -d "terraform/environments/sandbox" ]; then
    cd terraform/environments/sandbox
    if terraform output karpenter_instance_profile_name &> /dev/null; then
        INSTANCE_PROFILE=$(terraform output -raw karpenter_instance_profile_name)
    else
        INSTANCE_PROFILE="${CLUSTER_NAME}-karpenter-node-instance-profile"
        echo -e "${YELLOW}⚠️  Using default instance profile name: $INSTANCE_PROFILE${NC}"
    fi
    cd - &> /dev/null
else
    INSTANCE_PROFILE="${CLUSTER_NAME}-karpenter-node-instance-profile"
    echo -e "${YELLOW}⚠️  Using default instance profile name: $INSTANCE_PROFILE${NC}"
fi
echo ""

# Get queue name
echo "4. Getting Karpenter interruption queue name..."
if [ -d "terraform/environments/sandbox" ]; then
    cd terraform/environments/sandbox
    if terraform output karpenter_queue_name &> /dev/null; then
        QUEUE_NAME=$(terraform output -raw karpenter_queue_name)
    else
        QUEUE_NAME="${CLUSTER_NAME}-karpenter-interruptions"
        echo -e "${YELLOW}⚠️  Using default queue name: $QUEUE_NAME${NC}"
    fi
    cd - &> /dev/null
else
    QUEUE_NAME="${CLUSTER_NAME}-karpenter-interruptions"
    echo -e "${YELLOW}⚠️  Using default queue name: $QUEUE_NAME${NC}"
fi
echo ""

# Create namespace if it doesn't exist
echo "5. Creating namespace if needed..."
kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -
echo -e "${GREEN}✅ Namespace ready${NC}"
echo ""

# Install Karpenter
echo "6. Installing Karpenter..."
helm upgrade --install karpenter oci://public.ecr.aws/karpenter/karpenter \
  --version v0.37.0 \
  --namespace "$NAMESPACE" \
  --create-namespace \
  --set serviceAccount.annotations."eks\.amazonaws\.com/role-arn"="$KARPENTER_ROLE_ARN" \
  --set settings.clusterName="$CLUSTER_NAME" \
  --set settings.defaultInstanceProfile="$INSTANCE_PROFILE" \
  --set settings.interruptionQueue="$QUEUE_NAME" \
  --wait

echo -e "${GREEN}✅ Karpenter installed${NC}"
echo ""

# Wait for Karpenter pod to be ready
echo "7. Waiting for Karpenter pod to be ready..."
kubectl wait --for=condition=ready pod \
  -l app.kubernetes.io/name=karpenter \
  -n "$NAMESPACE" \
  --timeout=300s

echo -e "${GREEN}✅ Karpenter pod is ready${NC}"
echo ""

# Apply NodePool and EC2NodeClass
echo "8. Applying Karpenter NodePool and EC2NodeClass..."
cd "$(dirname "$0")/.." || exit

# Update cluster name in manifests
sed -i.bak "s/devops-sandbox-cluster/$CLUSTER_NAME/g" kubernetes-manifests/karpenter/ec2nodeclass.yaml
sed -i.bak "s/devops-sandbox-cluster/$CLUSTER_NAME/g" kubernetes-manifests/karpenter/nodepool.yaml

kubectl apply -f kubernetes-manifests/karpenter/ec2nodeclass.yaml
kubectl apply -f kubernetes-manifests/karpenter/nodepool.yaml

# Restore original files
mv kubernetes-manifests/karpenter/ec2nodeclass.yaml.bak kubernetes-manifests/karpenter/ec2nodeclass.yaml 2>/dev/null || true
mv kubernetes-manifests/karpenter/nodepool.yaml.bak kubernetes-manifests/karpenter/nodepool.yaml 2>/dev/null || true

echo -e "${GREEN}✅ NodePool and EC2NodeClass applied${NC}"
echo ""

# Verify installation
echo "9. Verifying installation..."
kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=karpenter
kubectl get nodepool
kubectl get ec2nodeclass

echo ""
echo "=========================================="
echo -e "${GREEN}🎉 Karpenter installation complete!${NC}"
echo "=========================================="
echo ""
echo "To test Karpenter, deploy a pod with nodeSelector:"
echo ""
cat <<EOF
kubectl apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: karpenter-test
spec:
  nodeSelector:
    intent: apps
  tolerations:
    - key: spot
      operator: Equal
      value: "true"
      effect: NoSchedule
  containers:
  - name: test
    image: nginx
    resources:
      requests:
        cpu: 1
        memory: 1Gi
EOF
echo ""
echo "Watch for new node creation:"
echo "  kubectl get nodes -w"
echo ""

