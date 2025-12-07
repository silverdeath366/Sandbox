#!/bin/bash
# Comprehensive Infrastructure Health Test Script
# This script verifies all infrastructure components are working correctly

set -e

NAMESPACE="base-services"
CLUSTER_NAME="devops-sandbox-cluster"
REGION="us-east-1"

echo "🔍 WEEK 0 INFRASTRUCTURE HEALTH CHECK"
echo "======================================"
echo ""

# Colors for output
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

PASSED=0
FAILED=0

# Function to check status
check() {
    if [ $? -eq 0 ]; then
        echo -e "${GREEN}✅ PASS${NC}: $1"
        ((PASSED++))
        return 0
    else
        echo -e "${RED}❌ FAIL${NC}: $1"
        ((FAILED++))
        return 1
    fi
}

echo "📋 INFRASTRUCTURE HEALTH"
echo "------------------------"
echo ""

# 1. Check EKS cluster reachable
echo "1. Checking EKS cluster connectivity..."
if kubectl cluster-info &>/dev/null; then
    check "EKS cluster is reachable"
    echo "   Cluster endpoint: $(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')"
else
    check "EKS cluster is reachable"
fi
echo ""

# 2. Check nodes
echo "2. Checking cluster nodes..."
NODES=$(kubectl get nodes --no-headers 2>/dev/null | wc -l)
if [ "$NODES" -gt 0 ]; then
    check "Cluster has $NODES node(s)"
    kubectl get nodes
else
    check "Cluster has nodes"
fi
echo ""

# 3. Check VPC setup
echo "3. Checking VPC setup..."
VPC_ID=$(terraform -chdir=terraform/environments/sandbox output -raw vpc_id 2>/dev/null || echo "")
if [ -n "$VPC_ID" ]; then
    check "VPC exists: $VPC_ID"
    # Verify in AWS
    if aws ec2 describe-vpcs --vpc-ids "$VPC_ID" --region "$REGION" &>/dev/null; then
        echo "   ✅ VPC verified in AWS Console"
    fi
else
    echo -e "${YELLOW}⚠️  WARNING${NC}: Could not get VPC ID from Terraform"
fi
echo ""

# 4. Check subnets
echo "4. Checking subnets..."
PRIVATE_SUBNET=$(terraform -chdir=terraform/environments/sandbox output -raw private_subnet_id 2>/dev/null || echo "")
PUBLIC_SUBNET=$(terraform -chdir=terraform/environments/sandbox output -raw public_subnet_id 2>/dev/null || echo "")
if [ -n "$PRIVATE_SUBNET" ] && [ -n "$PUBLIC_SUBNET" ]; then
    check "Subnets configured (Private: $PRIVATE_SUBNET, Public: $PUBLIC_SUBNET)"
else
    echo -e "${YELLOW}⚠️  WARNING${NC}: Could not get subnet IDs from Terraform"
fi
echo ""

# 5. Test NAT Gateway (internet access from private subnet)
echo "5. Testing NAT Gateway (internet access from private pods)..."
cat <<EOF | kubectl apply -f - &>/dev/null || true
apiVersion: v1
kind: Pod
metadata:
  name: nat-test
  namespace: default
spec:
  containers:
  - name: curl
    image: curlimages/curl:latest
    command: ["sleep", "3600"]
EOF

sleep 5
if kubectl exec -n default nat-test -- curl -s --max-time 5 ifconfig.me &>/dev/null; then
    check "NAT Gateway working - pods can access internet"
else
    check "NAT Gateway working - pods can access internet"
fi
kubectl delete pod nat-test -n default --ignore-not-found=true &>/dev/null
echo ""

# 6. Check Terraform state backend
echo "6. Checking Terraform state backend..."
if aws s3 ls "s3://devops-tfstate" &>/dev/null; then
    check "S3 bucket 'devops-tfstate' exists"
    STATE_FILES=$(aws s3 ls "s3://devops-tfstate/sandbox/" 2>/dev/null | wc -l)
    if [ "$STATE_FILES" -gt 0 ]; then
        echo "   ✅ State files found in S3"
    fi
else
    check "S3 bucket 'devops-tfstate' exists"
fi

if aws dynamodb describe-table --table-name "devops-tfstate-lock" --region "$REGION" &>/dev/null; then
    check "DynamoDB table 'devops-tfstate-lock' exists"
else
    check "DynamoDB table 'devops-tfstate-lock' exists"
fi
echo ""

# 7. Check Karpenter
echo "7. Checking Karpenter..."
KARPENTER_POD=$(kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=karpenter -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
if [ -n "$KARPENTER_POD" ]; then
    KARPENTER_STATUS=$(kubectl get pod "$KARPENTER_POD" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
    if [ "$KARPENTER_STATUS" = "Running" ]; then
        check "Karpenter pod is running: $KARPENTER_POD"
    else
        check "Karpenter pod is running"
    fi
    
    # Check NodePool
    if kubectl get nodepool &>/dev/null; then
        echo "   ✅ NodePool exists"
        kubectl get nodepool
    fi
    
    # Check EC2NodeClass
    if kubectl get ec2nodeclass &>/dev/null; then
        echo "   ✅ EC2NodeClass exists"
    fi
else
    check "Karpenter pod is running"
fi
echo ""

# 8. Check Spot instances
echo "8. Checking Spot instances..."
SPOT_INSTANCES=$(aws ec2 describe-instances --region "$REGION" --filters "Name=instance-lifecycle,Values=spot" "Name=tag:karpenter.sh/nodepool,Values=spot-nodepool" --query 'Reservations[*].Instances[*].InstanceId' --output text 2>/dev/null | wc -w)
if [ "$SPOT_INSTANCES" -gt 0 ]; then
    check "Spot instances found: $SPOT_INSTANCES"
else
    echo -e "${YELLOW}⚠️  INFO${NC}: No spot instances currently running (this is normal if no workloads require them)"
fi
echo ""

echo "🚀 BASE SERVICES OPERATIONAL"
echo "----------------------------"
echo ""

# 9. Check ArgoCD
echo "9. Checking ArgoCD..."
ARGOCD_POD=$(kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=argocd-server -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
if [ -n "$ARGOCD_POD" ]; then
    ARGOCD_STATUS=$(kubectl get pod "$ARGOCD_POD" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
    if [ "$ARGOCD_STATUS" = "Running" ]; then
        check "ArgoCD server is running: $ARGOCD_POD"
        # Try to get ArgoCD admin password
        ARGOCD_PASSWORD=$(kubectl -n "$NAMESPACE" get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" 2>/dev/null | base64 -d || echo "")
        if [ -n "$ARGOCD_PASSWORD" ]; then
            echo "   ✅ ArgoCD admin password available"
        fi
    else
        check "ArgoCD server is running"
    fi
else
    check "ArgoCD server is running"
fi
echo ""

# 10. Check Vault
echo "10. Checking Vault..."
VAULT_POD=$(kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=vault -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
if [ -n "$VAULT_POD" ]; then
    VAULT_STATUS=$(kubectl get pod "$VAULT_POD" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
    if [ "$VAULT_STATUS" = "Running" ]; then
        check "Vault pod is running: $VAULT_POD"
    else
        check "Vault pod is running"
    fi
else
    check "Vault pod is running"
fi
echo ""

# 11. Check Prometheus
echo "11. Checking Prometheus..."
PROM_POD=$(kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=prometheus -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
if [ -n "$PROM_POD" ]; then
    PROM_STATUS=$(kubectl get pod "$PROM_POD" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
    if [ "$PROM_STATUS" = "Running" ]; then
        check "Prometheus pod is running: $PROM_POD"
        # Check targets
        TARGETS=$(kubectl exec -n "$NAMESPACE" "$PROM_POD" -- wget -qO- http://localhost:9090/api/v1/targets 2>/dev/null | grep -o '"health":"up"' | wc -l || echo "0")
        echo "   ℹ️  Prometheus targets up: $TARGETS"
    else
        check "Prometheus pod is running"
    fi
else
    check "Prometheus pod is running"
fi
echo ""

# 12. Check Grafana
echo "12. Checking Grafana..."
GRAFANA_POD=$(kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=grafana -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
if [ -n "$GRAFANA_POD" ]; then
    GRAFANA_STATUS=$(kubectl get pod "$GRAFANA_POD" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
    if [ "$GRAFANA_STATUS" = "Running" ]; then
        check "Grafana pod is running: $GRAFANA_POD"
    else
        check "Grafana pod is running"
    fi
else
    check "Grafana pod is running"
fi
echo ""

# 13. Check Jenkins
echo "13. Checking Jenkins..."
JENKINS_POD=$(kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=jenkins -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
if [ -n "$JENKINS_POD" ]; then
    JENKINS_STATUS=$(kubectl get pod "$JENKINS_POD" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
    if [ "$JENKINS_STATUS" = "Running" ]; then
        check "Jenkins pod is running: $JENKINS_POD"
    else
        check "Jenkins pod is running"
    fi
else
    check "Jenkins pod is running"
fi
echo ""

# 14. Check NGINX Ingress
echo "14. Checking NGINX Ingress..."
INGRESS_POD=$(kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/component=controller -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
if [ -n "$INGRESS_POD" ]; then
    INGRESS_STATUS=$(kubectl get pod "$INGRESS_POD" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
    if [ "$INGRESS_STATUS" = "Running" ]; then
        check "NGINX Ingress controller is running: $INGRESS_POD"
        # Get LoadBalancer URL
        LB_URL=$(kubectl get svc nginx-ingress-controller -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || echo "")
        if [ -n "$LB_URL" ]; then
            echo "   ✅ LoadBalancer URL: $LB_URL"
        else
            echo "   ℹ️  LoadBalancer pending..."
        fi
    else
        check "NGINX Ingress controller is running"
    fi
else
    check "NGINX Ingress controller is running"
fi
echo ""

# 15. Check namespace isolation
echo "15. Checking namespace isolation..."
NETPOL_COUNT=$(kubectl get netpol -A --no-headers 2>/dev/null | wc -l)
if [ "$NETPOL_COUNT" -gt 0 ]; then
    echo "   ℹ️  Network policies found: $NETPOL_COUNT"
    kubectl get netpol -A
else
    echo -e "${YELLOW}⚠️  INFO${NC}: No network policies configured yet"
fi
echo ""

# 16. Check resource quotas
echo "16. Checking resource quotas..."
QUOTA=$(kubectl get quota -n "$NAMESPACE" --no-headers 2>/dev/null | wc -l)
if [ "$QUOTA" -gt 0 ]; then
    check "Resource quotas configured in $NAMESPACE namespace"
    kubectl describe quota -n "$NAMESPACE"
else
    check "Resource quotas configured in $NAMESPACE namespace"
fi
echo ""

# 17. Check IAM roles for service accounts
echo "17. Checking IAM roles for service accounts..."
SERVICE_ACCOUNTS=$(kubectl get sa -n "$NAMESPACE" --no-headers 2>/dev/null | wc -l)
if [ "$SERVICE_ACCOUNTS" -gt 0 ]; then
    echo "   ℹ️  Service accounts found: $SERVICE_ACCOUNTS"
    # Check if any have IAM role annotations
    kubectl get sa -n "$NAMESPACE" -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.metadata.annotations.eks\.amazonaws\.com/role-arn}{"\n"}{end}' | grep -v "^$" || echo "   ℹ️  No IAM role annotations found"
else
    echo -e "${YELLOW}⚠️  WARNING${NC}: No service accounts found"
fi
echo ""

# Summary
echo "======================================"
echo "📊 TEST SUMMARY"
echo "======================================"
echo -e "${GREEN}✅ Passed: $PASSED${NC}"
echo -e "${RED}❌ Failed: $FAILED${NC}"
echo ""

if [ $FAILED -eq 0 ]; then
    echo -e "${GREEN}🎉 All infrastructure checks passed!${NC}"
    exit 0
else
    echo -e "${YELLOW}⚠️  Some checks failed. Please review the output above.${NC}"
    exit 1
fi

