#!/bin/bash
# Week 0 Verification Script
# Verifies all checklist items for Week 0 DevOps Sandbox setup

set -e

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

PASSED=0
FAILED=0
WARNINGS=0

NAMESPACE="base-services"
CLUSTER_NAME=""

# Function to check status
check() {
    if [ $? -eq 0 ]; then
        echo -e "${GREEN}✅ $1${NC}"
        ((PASSED++))
        return 0
    else
        echo -e "${RED}❌ $1${NC}"
        ((FAILED++))
        return 1
    fi
}

warn() {
    echo -e "${YELLOW}⚠️  $1${NC}"
    ((WARNINGS++))
}

echo "=========================================="
echo "Week 0 DevOps Sandbox Verification"
echo "=========================================="
echo ""

# Get cluster name
if command -v kubectl &> /dev/null; then
    CLUSTER_NAME=$(kubectl config current-context 2>/dev/null | cut -d'/' -f2 || echo "")
fi

echo "Cluster: ${CLUSTER_NAME:-Not configured}"
echo "Namespace: $NAMESPACE"
echo ""

# ==========================================
# Infrastructure Health Checks
# ==========================================
echo "=========================================="
echo "🏗️  Infrastructure Health"
echo "=========================================="
echo ""

# 1. EKS cluster up & reachable
echo "1. Checking EKS cluster connectivity..."
if kubectl get nodes &> /dev/null; then
    NODE_COUNT=$(kubectl get nodes --no-headers 2>/dev/null | wc -l)
    READY_NODES=$(kubectl get nodes --no-headers 2>/dev/null | grep -c Ready || echo "0")
    check "EKS cluster reachable (Nodes: $READY_NODES/$NODE_COUNT ready)"
    kubectl get nodes
else
    check "EKS cluster reachable"
fi
echo ""

# 2. Check pods
echo "2. Checking pods status..."
kubectl get pods -A --no-headers 2>/dev/null | head -10
TOTAL_PODS=$(kubectl get pods -A --no-headers 2>/dev/null | wc -l)
RUNNING_PODS=$(kubectl get pods -A --no-headers 2>/dev/null | grep -c Running || echo "0")
echo "   Total pods: $TOTAL_PODS, Running: $RUNNING_PODS"
echo ""

# 3. VPC setup (check via Terraform output)
echo "3. Checking VPC configuration..."
if [ -d "terraform/environments/sandbox" ]; then
    cd terraform/environments/sandbox
    if terraform output vpc_id &> /dev/null; then
        VPC_ID=$(terraform output -raw vpc_id 2>/dev/null || echo "")
        if [ -n "$VPC_ID" ]; then
            check "VPC configured: $VPC_ID"
        else
            warn "VPC ID not found in Terraform output"
        fi
    else
        warn "Terraform output not available (run terraform apply first)"
    fi
    cd - &> /dev/null
else
    warn "Terraform directory not found"
fi
echo ""

# 4. Karpenter working
echo "4. Checking Karpenter..."
KARPENTER_POD=$(kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=karpenter --no-headers 2>/dev/null | head -1 | awk '{print $1}' || echo "")
if [ -n "$KARPENTER_POD" ]; then
    KARPENTER_STATUS=$(kubectl get pod "$KARPENTER_POD" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
    if [ "$KARPENTER_STATUS" = "Running" ]; then
        check "Karpenter controller running: $KARPENTER_POD"
    else
        warn "Karpenter pod exists but not running: $KARPENTER_STATUS"
    fi
else
    warn "Karpenter not deployed (install manually or via Terraform)"
fi

# Check for Karpenter NodePool and EC2NodeClass
NODEPOOL_COUNT=$(kubectl get nodepool -A --no-headers 2>/dev/null | wc -l)
NODECLASS_COUNT=$(kubectl get ec2nodeclass -A --no-headers 2>/dev/null | wc -l)
if [ "$NODEPOOL_COUNT" -gt 0 ] && [ "$NODECLASS_COUNT" -gt 0 ]; then
    echo "   ✅ Karpenter NodePool and EC2NodeClass configured"
else
    warn "Karpenter NodePool or EC2NodeClass not found"
fi
echo ""

# 5. Spot instance usage
echo "5. Checking Spot instance usage..."
if command -v aws &> /dev/null; then
    SPOT_INSTANCES=$(aws ec2 describe-instances \
        --filters "Name=instance-lifecycle,Values=spot" "Name=instance-state-name,Values=running" \
        --query 'Reservations[*].Instances[*].[InstanceId,InstanceType]' \
        --output text 2>/dev/null | wc -l || echo "0")
    if [ "$SPOT_INSTANCES" -gt 0 ]; then
        check "Spot instances in use: $SPOT_INSTANCES"
        aws ec2 describe-instances \
            --filters "Name=instance-lifecycle,Values=spot" "Name=instance-state-name,Values=running" \
            --query 'Reservations[*].Instances[*].[InstanceId,InstanceType,SpotInstanceRequestId]' \
            --output table 2>/dev/null || true
    else
        warn "No Spot instances currently running (Karpenter will create them when needed)"
    fi
else
    warn "AWS CLI not available - cannot check Spot instances"
fi
echo ""

# 6. Terraform state stored remotely
echo "6. Checking Terraform backend..."
if [ -f "terraform/environments/sandbox/main.tf" ]; then
    if grep -q 'backend "s3"' terraform/environments/sandbox/main.tf 2>/dev/null; then
        check "Terraform S3 backend configured"
        # Try to get backend info
        if [ -d "terraform/environments/sandbox" ]; then
            cd terraform/environments/sandbox
            if terraform init -backend=true &> /dev/null; then
                echo "   ✅ Backend connection successful"
            fi
            cd - &> /dev/null
        fi
    else
        warn "Terraform using local backend (should migrate to S3)"
    fi
else
    warn "Terraform configuration not found"
fi
echo ""

# ==========================================
# Base Services Operational
# ==========================================
echo "=========================================="
echo "🚀 Base Services Operational"
echo "=========================================="
echo ""

# 7. ArgoCD
echo "7. Checking ArgoCD..."
ARGOCD_POD=$(kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=argocd-server --no-headers 2>/dev/null | head -1 | awk '{print $1}' || echo "")
if [ -n "$ARGOCD_POD" ]; then
    ARGOCD_STATUS=$(kubectl get pod "$ARGOCD_POD" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
    if [ "$ARGOCD_STATUS" = "Running" ]; then
        check "ArgoCD server running: $ARGOCD_POD"
        ARGOCD_PASSWORD=$(kubectl -n "$NAMESPACE" get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" 2>/dev/null | base64 -d 2>/dev/null || echo "")
        if [ -n "$ARGOCD_PASSWORD" ]; then
            echo "   ✅ ArgoCD admin password available"
            echo "   📝 Username: admin"
            echo "   📝 Password: $ARGOCD_PASSWORD"
        fi
    else
        warn "ArgoCD pod exists but not running: $ARGOCD_STATUS"
    fi
else
    warn "ArgoCD not deployed"
fi
echo ""

# 8. Vault
echo "8. Checking Vault..."
VAULT_POD=$(kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=vault --no-headers 2>/dev/null | head -1 | awk '{print $1}' || echo "")
if [ -n "$VAULT_POD" ]; then
    VAULT_STATUS=$(kubectl get pod "$VAULT_POD" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
    if [ "$VAULT_STATUS" = "Running" ]; then
        check "Vault pod running: $VAULT_POD"
        # Check if vault is initialized and unsealed
        if kubectl exec -n "$NAMESPACE" "$VAULT_POD" -- vault status &> /dev/null; then
            echo "   ✅ Vault is initialized and unsealed"
        else
            warn "Vault may not be initialized or is sealed"
        fi
    else
        warn "Vault pod exists but not running: $VAULT_STATUS"
    fi
else
    warn "Vault not deployed"
fi
echo ""

# 9. Prometheus
echo "9. Checking Prometheus..."
PROM_POD=$(kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=prometheus --no-headers 2>/dev/null | head -1 | awk '{print $1}' || echo "")
if [ -n "$PROM_POD" ]; then
    PROM_STATUS=$(kubectl get pod "$PROM_POD" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
    if [ "$PROM_STATUS" = "Running" ]; then
        check "Prometheus running: $PROM_POD"
    else
        warn "Prometheus pod exists but not running: $PROM_STATUS"
    fi
else
    warn "Prometheus not deployed"
fi
echo ""

# 10. Grafana
echo "10. Checking Grafana..."
GRAFANA_POD=$(kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=grafana --no-headers 2>/dev/null | head -1 | awk '{print $1}' || echo "")
if [ -n "$GRAFANA_POD" ]; then
    GRAFANA_STATUS=$(kubectl get pod "$GRAFANA_POD" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
    if [ "$GRAFANA_STATUS" = "Running" ]; then
        check "Grafana running: $GRAFANA_POD"
        GRAFANA_PASSWORD=$(kubectl get secret -n "$NAMESPACE" prometheus-grafana -o jsonpath="{.data.admin-password}" 2>/dev/null | base64 -d 2>/dev/null || echo "admin")
        echo "   📝 Username: admin"
        echo "   📝 Password: ${GRAFANA_PASSWORD:-admin}"
    else
        warn "Grafana pod exists but not running: $GRAFANA_STATUS"
    fi
else
    warn "Grafana not deployed"
fi
echo ""

# 11. Jenkins
echo "11. Checking Jenkins..."
JENKINS_POD=$(kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=jenkins --no-headers 2>/dev/null | head -1 | awk '{print $1}' || echo "")
if [ -n "$JENKINS_POD" ]; then
    JENKINS_STATUS=$(kubectl get pod "$JENKINS_POD" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
    if [ "$JENKINS_STATUS" = "Running" ]; then
        check "Jenkins running: $JENKINS_POD"
    else
        warn "Jenkins pod exists but not running: $JENKINS_STATUS"
    fi
else
    warn "Jenkins not deployed"
fi
echo ""

# 12. NGINX Ingress
echo "12. Checking NGINX Ingress..."
INGRESS_POD=$(kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/component=controller --no-headers 2>/dev/null | head -1 | awk '{print $1}' || echo "")
if [ -n "$INGRESS_POD" ]; then
    INGRESS_STATUS=$(kubectl get pod "$INGRESS_POD" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
    if [ "$INGRESS_STATUS" = "Running" ]; then
        check "NGINX Ingress running: $INGRESS_POD"
        LB_URL=$(kubectl get svc nginx-ingress-controller -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || echo "")
        if [ -n "$LB_URL" ]; then
            echo "   ✅ LoadBalancer URL: $LB_URL"
        fi
    else
        warn "NGINX Ingress pod exists but not running: $INGRESS_STATUS"
    fi
else
    warn "NGINX Ingress not deployed"
fi
echo ""

# 13. Namespace isolation
echo "13. Checking namespace isolation..."
NETPOL_COUNT=$(kubectl get netpol -A --no-headers 2>/dev/null | wc -l)
if [ "$NETPOL_COUNT" -gt 0 ]; then
    check "Network policies configured: $NETPOL_COUNT"
    kubectl get netpol -A
else
    warn "No network policies configured"
fi
echo ""

# 14. Resource quotas
echo "14. Checking resource quotas..."
QUOTA_COUNT=$(kubectl get quota -n "$NAMESPACE" --no-headers 2>/dev/null | wc -l)
if [ "$QUOTA_COUNT" -gt 0 ]; then
    check "Resource quotas configured: $QUOTA_COUNT"
    kubectl describe quota -n "$NAMESPACE" | head -20
else
    warn "No resource quotas found"
fi
echo ""

# 15. IAM roles for service accounts
echo "15. Checking IAM roles for service accounts..."
SA_WITH_IAM=$(kubectl get sa -n "$NAMESPACE" -o json 2>/dev/null | \
    jq -r '.items[] | select(.metadata.annotations."eks.amazonaws.com/role-arn") | .metadata.name' 2>/dev/null | wc -l || echo "0")
if [ "$SA_WITH_IAM" -gt 0 ]; then
    check "Service accounts with IAM roles: $SA_WITH_IAM"
    kubectl get sa -n "$NAMESPACE" -o json | \
        jq -r '.items[] | select(.metadata.annotations."eks.amazonaws.com/role-arn") | "\(.metadata.name): \(.metadata.annotations."eks.amazonaws.com/role-arn")"' 2>/dev/null || true
else
    warn "No service accounts with IAM roles found"
fi
echo ""

# ==========================================
# Cost Monitoring
# ==========================================
echo "=========================================="
echo "💰 Cost Monitoring"
echo "=========================================="
echo ""

# 16. CloudWatch billing alerts
echo "16. Checking CloudWatch billing alerts..."
if command -v aws &> /dev/null; then
    ALARM_COUNT=$(aws cloudwatch describe-alarms --alarm-name-prefix "billing" \
        --query 'length(MetricAlarms)' --output text 2>/dev/null || echo "0")
    if [ "$ALARM_COUNT" -gt 0 ]; then
        check "CloudWatch billing alarms configured: $ALARM_COUNT"
        aws cloudwatch describe-alarms --alarm-name-prefix "billing" \
            --query 'MetricAlarms[*].[AlarmName,Threshold]' --output table 2>/dev/null || true
    else
        warn "No CloudWatch billing alarms found"
    fi
else
    warn "AWS CLI not available - cannot check billing alarms"
fi
echo ""

# 17. S3/DynamoDB backend
echo "17. Checking Terraform backend resources..."
if command -v aws &> /dev/null; then
    S3_BUCKET=$(aws s3api list-buckets --query 'Buckets[?contains(Name, `tfstate`) || contains(Name, `terraform`)].Name' --output text 2>/dev/null | head -1 || echo "")
    if [ -n "$S3_BUCKET" ]; then
        check "S3 backend bucket exists: $S3_BUCKET"
    else
        warn "S3 backend bucket not found"
    fi
    
    DYNAMODB_TABLE=$(aws dynamodb list-tables --query 'TableNames[?contains(@, `tfstate`) || contains(@, `terraform`) || contains(@, `lock`)]' --output text 2>/dev/null | head -1 || echo "")
    if [ -n "$DYNAMODB_TABLE" ]; then
        check "DynamoDB lock table exists: $DYNAMODB_TABLE"
    else
        warn "DynamoDB lock table not found"
    fi
else
    warn "AWS CLI not available - cannot check backend resources"
fi
echo ""

# ==========================================
# Summary
# ==========================================
echo "=========================================="
echo "📊 Verification Summary"
echo "=========================================="
echo ""
echo -e "${GREEN}✅ Passed: $PASSED${NC}"
echo -e "${YELLOW}⚠️  Warnings: $WARNINGS${NC}"
echo -e "${RED}❌ Failed: $FAILED${NC}"
echo ""

if [ $FAILED -eq 0 ] && [ $WARNINGS -eq 0 ]; then
    echo -e "${GREEN}🎉 All checks passed! Week 0 setup is complete.${NC}"
    exit 0
elif [ $FAILED -eq 0 ]; then
    echo -e "${YELLOW}⚠️  Setup complete with some warnings. Review above.${NC}"
    exit 0
else
    echo -e "${RED}❌ Some checks failed. Please review and fix issues.${NC}"
    exit 1
fi

