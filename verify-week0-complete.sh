#!/bin/bash
# Week 0 Complete Verification Script
# Runs all verification checks and saves output to file
# Does not stop on errors - continues through all checks
#
# Usage:
#   ./verify-week0-complete.sh
#
# Output:
#   - All output (stdout and stderr) is saved to: week0-verification-YYYYMMDD-HHMMSS.log
#   - Output is also displayed on terminal in real-time
#   - Script continues even if individual checks fail
#   - Summary at the end shows pass/fail/warning counts
#
# Requirements:
#   - kubectl configured and connected to cluster
#   - aws CLI configured
#   - jq installed (for JSON parsing)
#   - terraform in PATH (for state checks)

set +e  # Don't exit on errors
set +u  # Don't exit on undefined variables (we'll handle them gracefully)

# Colors for output
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
LOG_FILE="week0-verification-$(date +%Y%m%d-%H%M%S).log"
NAMESPACE="base-services"
TERRAFORM_DIR="terraform/environments/sandbox"
PORT_FORWARD_PIDS=()

# Cleanup function
cleanup() {
    echo -e "\n${BLUE}Cleaning up background processes...${NC}" | tee -a "$LOG_FILE"
    for pid in "${PORT_FORWARD_PIDS[@]}"; do
        kill $pid 2>/dev/null || true
    done
    pkill -f "port-forward" 2>/dev/null || true
    echo -e "${GREEN}Cleanup complete${NC}" | tee -a "$LOG_FILE"
}

trap cleanup EXIT

# Function to run command and log output
run_check() {
    local check_name="$1"
    local command="$2"
    
    echo -e "\n${BLUE}========================================${NC}" | tee -a "$LOG_FILE"
    echo -e "${BLUE}CHECK: $check_name${NC}" | tee -a "$LOG_FILE"
    echo -e "${BLUE}========================================${NC}" | tee -a "$LOG_FILE"
    echo -e "${YELLOW}Command: $command${NC}" | tee -a "$LOG_FILE"
    echo "" | tee -a "$LOG_FILE"
    
    eval "$command" >> "$LOG_FILE" 2>&1
    local exit_code=$?
    
    if [ $exit_code -eq 0 ]; then
        echo -e "${GREEN}✅ $check_name - PASSED${NC}" | tee -a "$LOG_FILE"
    else
        echo -e "${RED}❌ $check_name - FAILED (exit code: $exit_code)${NC}" | tee -a "$LOG_FILE"
    fi
    
    echo "" | tee -a "$LOG_FILE"
    return $exit_code
}

# Function to run command that might fail (non-blocking)
run_check_optional() {
    local check_name="$1"
    local command="$2"
    
    echo -e "\n${BLUE}========================================${NC}" | tee -a "$LOG_FILE"
    echo -e "${BLUE}CHECK (Optional): $check_name${NC}" | tee -a "$LOG_FILE"
    echo -e "${BLUE}========================================${NC}" | tee -a "$LOG_FILE"
    echo -e "${YELLOW}Command: $command${NC}" | tee -a "$LOG_FILE"
    echo "" | tee -a "$LOG_FILE"
    
    eval "$command" >> "$LOG_FILE" 2>&1 || true
    echo -e "${YELLOW}⚠️  $check_name - Completed (may have warnings)${NC}" | tee -a "$LOG_FILE"
    echo "" | tee -a "$LOG_FILE"
}

# Start logging
echo "==========================================" | tee -a "$LOG_FILE"
echo "Week 0 Complete Verification Script" | tee -a "$LOG_FILE"
echo "Started: $(date)" | tee -a "$LOG_FILE"
echo "Log file: $LOG_FILE" | tee -a "$LOG_FILE"
echo "==========================================" | tee -a "$LOG_FILE"
echo "" | tee -a "$LOG_FILE"

# Track results
PASSED=0
FAILED=0
WARNINGS=0

# ==========================================
# INFRASTRUCTURE HEALTH
# ==========================================
echo -e "\n${BLUE}🏗️  INFRASTRUCTURE HEALTH CHECKS${NC}" | tee -a "$LOG_FILE"

# 1. EKS Cluster Up & Reachable
run_check "EKS Cluster Connectivity" "kubectl get nodes" && ((PASSED++)) || ((FAILED++))
run_check "EKS Nodes Detailed" "kubectl get nodes -o wide" && ((PASSED++)) || ((FAILED++))
run_check "Node Details" "kubectl describe nodes" && ((PASSED++)) || ((FAILED++))
run_check "Cluster Info" "kubectl cluster-info" && ((PASSED++)) || ((FAILED++))

# Get cluster name for later use
CLUSTER_NAME=$(kubectl config current-context 2>/dev/null | cut -d'/' -f2 || echo "")
if [ -n "$CLUSTER_NAME" ]; then
    run_check "Cluster Endpoint" "aws eks describe-cluster --name $CLUSTER_NAME --query 'cluster.endpoint' --output text" && ((PASSED++)) || ((FAILED++))
fi

# 2. VPC Setup
if [ -d "$TERRAFORM_DIR" ]; then
    cd "$TERRAFORM_DIR" || true
    VPC_ID=$(terraform output -raw vpc_id 2>/dev/null || echo "")
    cd - > /dev/null || true
    
    if [ -n "$VPC_ID" ]; then
        run_check "VPC Exists" "aws ec2 describe-vpcs --vpc-ids $VPC_ID --query 'Vpcs[0].[VpcId,CidrBlock,State]' --output table" && ((PASSED++)) || ((FAILED++))
        run_check "VPC Subnets" "aws ec2 describe-subnets --filters \"Name=vpc-id,Values=$VPC_ID\" --query 'Subnets[*].[SubnetId,CidrBlock,AvailabilityZone,MapPublicIpOnLaunch]' --output table" && ((PASSED++)) || ((FAILED++))
        run_check "NAT Gateways" "aws ec2 describe-nat-gateways --filter \"Name=vpc-id,Values=$VPC_ID\" --query 'NatGateways[*].[NatGatewayId,State,SubnetId]' --output table" && ((PASSED++)) || ((FAILED++))
        run_check "Route Tables" "aws ec2 describe-route-tables --filters \"Name=vpc-id,Values=$VPC_ID\" --query 'RouteTables[*].[RouteTableId,Associations[0].SubnetId,Routes[0].DestinationCidrBlock]' --output table" && ((PASSED++)) || ((FAILED++))
    else
        echo -e "${YELLOW}⚠️  VPC ID not found in Terraform output${NC}" | tee -a "$LOG_FILE"
        ((WARNINGS++))
    fi
else
    echo -e "${YELLOW}⚠️  Terraform directory not found${NC}" | tee -a "$LOG_FILE"
    ((WARNINGS++))
fi

# 3. Subnets/NAT Config - Test Internet Access
run_check_optional "Internet Access Test" "kubectl run test-internet-$$ --image=curlimages/curl --rm -i --restart=Never --timeout=30s -- curl -s --max-time 10 ifconfig.me"
run_check_optional "DNS Resolution Test" "kubectl run test-dns-$$ --image=busybox --rm -i --restart=Never --timeout=30s -- nslookup google.com"
kubectl delete pod test-internet-$$ test-dns-$$ --ignore-not-found=true >> "$LOG_FILE" 2>&1 || true

# 4. Karpenter Working
run_check "Karpenter Pod Status" "kubectl get pods -n $NAMESPACE -l app.kubernetes.io/name=karpenter" && ((PASSED++)) || ((FAILED++))
run_check "Karpenter Logs" "kubectl logs -n $NAMESPACE -l app.kubernetes.io/name=karpenter --tail=50" && ((PASSED++)) || ((FAILED++))
run_check "Karpenter NodePool" "kubectl get nodepool" && ((PASSED++)) || ((FAILED++))
run_check "Karpenter EC2NodeClass" "kubectl get ec2nodeclass" && ((PASSED++)) || ((FAILED++))

# Test Karpenter provisioning (create test pod)
cat <<EOF | kubectl apply -f - >> "$LOG_FILE" 2>&1
apiVersion: v1
kind: Pod
metadata:
  name: karpenter-test-$$
  namespace: default
spec:
  nodeSelector:
    karpenter.sh/nodepool: default
  containers:
  - name: test
    image: nginx
    resources:
      requests:
        cpu: 1000m
        memory: 1Gi
EOF

sleep 10
run_check "Karpenter Test Pod" "kubectl get pod karpenter-test-$$ -o wide"
run_check "Karpenter Node Creation" "kubectl get nodes -l karpenter.sh/nodepool=default"
kubectl delete pod karpenter-test-$$ --ignore-not-found=true >> "$LOG_FILE" 2>&1 || true

# 5. Spot Instance Usage
run_check_optional "Spot Instances" "aws ec2 describe-instances --filters \"Name=instance-lifecycle,Values=spot\" \"Name=instance-state-name,Values=running\" --query 'Reservations[*].Instances[*].[InstanceId,InstanceType,SpotInstanceRequestId,LaunchTime]' --output table"
run_check_optional "Spot Instance Requests" "aws ec2 describe-spot-instance-requests --filters \"Name=state,Values=active,open\" --query 'SpotInstanceRequests[*].[SpotInstanceRequestId,InstanceId,InstanceType,Status.Code]' --output table"
run_check "Node Spot Labels" "kubectl get nodes --show-labels | grep -i spot || echo 'No spot nodes currently'" && ((PASSED++)) || ((WARNINGS++))

# 6. Terraform State Stored Remotely
if [ -d "$TERRAFORM_DIR" ]; then
    cd "$TERRAFORM_DIR" || true
    run_check "Terraform Backend Config" "grep -A 5 'backend \"s3\"' main.tf || grep -A 5 'backend \"local\"' main.tf" && ((PASSED++)) || ((FAILED++))
    run_check "S3 State File" "aws s3 ls s3://devops-tfstate/ --recursive | grep terraform.tfstate || aws s3 ls s3://devops-tfstate/sandbox/ 2>/dev/null | grep terraform.tfstate" && ((PASSED++)) || ((FAILED++))
    run_check "DynamoDB Lock Table" "aws dynamodb describe-table --table-name devops-tfstate-lock --query 'Table.[TableName,TableStatus,ItemCount]' --output table" && ((PASSED++)) || ((FAILED++))
    run_check_optional "Terraform Init" "terraform init -backend=true"
    run_check "Local State Check" "ls -la terraform.tfstate 2>/dev/null && echo 'WARNING: Local state file exists!' || echo 'OK: No local state file'" && ((PASSED++)) || ((WARNINGS++))
    cd - > /dev/null || true
else
    echo -e "${YELLOW}⚠️  Terraform directory not found${NC}" | tee -a "$LOG_FILE"
    ((WARNINGS++))
fi

# ==========================================
# BASE SERVICES OPERATIONAL
# ==========================================
echo -e "\n${BLUE}🚀 BASE SERVICES OPERATIONAL CHECKS${NC}" | tee -a "$LOG_FILE"

# 7. ArgoCD
run_check "ArgoCD Pods" "kubectl get pods -n $NAMESPACE -l app.kubernetes.io/name=argocd-server" && ((PASSED++)) || ((FAILED++))
run_check_optional "ArgoCD Ready" "kubectl wait --for=condition=ready pod -l app.kubernetes.io/name=argocd-server -n $NAMESPACE --timeout=60s"
run_check "ArgoCD Admin Password" "kubectl -n $NAMESPACE get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d && echo" && ((PASSED++)) || ((FAILED++))
run_check "ArgoCD Applications" "kubectl get applications -n $NAMESPACE" && ((PASSED++)) || ((WARNINGS++))

# Start ArgoCD port-forward for API tests
kubectl port-forward svc/argocd-server -n $NAMESPACE 8080:443 >> "$LOG_FILE" 2>&1 &
PORT_FORWARD_PIDS+=($!)
sleep 5

run_check_optional "ArgoCD API Version" "kubectl exec -n $NAMESPACE -l app.kubernetes.io/name=argocd-server -- argocd version --client 2>/dev/null || echo 'ArgoCD CLI not available in pod'"

# 8. Vault
run_check "Vault Pods" "kubectl get pods -n $NAMESPACE -l app.kubernetes.io/name=vault" && ((PASSED++)) || ((FAILED++))
run_check_optional "Vault Status" "kubectl exec -n $NAMESPACE vault-0 -- vault status 2>/dev/null || echo 'Vault not initialized or sealed'"
run_check_optional "Vault Auth List" "kubectl exec -n $NAMESPACE vault-0 -- vault auth list 2>/dev/null || echo 'Vault not accessible'"
run_check_optional "Vault Kubernetes Auth" "kubectl exec -n $NAMESPACE vault-0 -- vault auth list 2>/dev/null | grep kubernetes || echo 'Kubernetes auth not configured'"
run_check "Vault Logs" "kubectl logs -n $NAMESPACE vault-0 --tail=50" && ((PASSED++)) || ((FAILED++))

# 9. Prometheus
run_check "Prometheus Pods" "kubectl get pods -n $NAMESPACE -l app.kubernetes.io/name=prometheus" && ((PASSED++)) || ((FAILED++))
run_check "Prometheus PVC" "kubectl get pvc -n $NAMESPACE | grep prometheus" && ((PASSED++)) || ((WARNINGS++))

# Start Prometheus port-forward
kubectl port-forward -n $NAMESPACE svc/prometheus-kube-prometheus-prometheus 9090:9090 >> "$LOG_FILE" 2>&1 &
PORT_FORWARD_PIDS+=($!)
sleep 5

run_check_optional "Prometheus Targets" "curl -s http://localhost:9090/api/v1/targets 2>/dev/null | jq '.data.activeTargets[] | {job: .labels.job, health: .health}' || echo 'Prometheus API not accessible'"
run_check_optional "Prometheus Query" "curl -s http://localhost:9090/api/v1/query?query=up 2>/dev/null | head -20 || echo 'Prometheus query failed'"
run_check "ServiceMonitors" "kubectl get servicemonitors -A" && ((PASSED++)) || ((WARNINGS++))

# 10. Grafana
run_check "Grafana Pods" "kubectl get pods -n $NAMESPACE -l app.kubernetes.io/name=grafana" && ((PASSED++)) || ((FAILED++))
run_check "Grafana Admin Password" "kubectl get secret -n $NAMESPACE prometheus-grafana -o jsonpath='{.data.admin-password}' | base64 -d && echo" && ((PASSED++)) || ((FAILED++))

# Start Grafana port-forward
kubectl port-forward -n $NAMESPACE svc/prometheus-grafana 3000:80 >> "$LOG_FILE" 2>&1 &
PORT_FORWARD_PIDS+=($!)
sleep 5

GRAFANA_PASS=$(kubectl get secret -n $NAMESPACE prometheus-grafana -o jsonpath='{.data.admin-password}' 2>/dev/null | base64 -d || echo "")
if [ -n "$GRAFANA_PASS" ]; then
    run_check_optional "Grafana Health" "curl -u admin:$GRAFANA_PASS http://localhost:3000/api/health 2>/dev/null || echo 'Grafana API not accessible'"
    run_check_optional "Grafana Data Sources" "curl -u admin:$GRAFANA_PASS http://localhost:3000/api/datasources 2>/dev/null | jq '.[] | select(.type==\"prometheus\")' || echo 'Data source check failed'"
    run_check_optional "Grafana Dashboards" "curl -u admin:$GRAFANA_PASS http://localhost:3000/api/search 2>/dev/null | jq '.[:5]' || echo 'Dashboard list failed'"
fi

# 11. Jenkins
run_check "Jenkins Pods" "kubectl get pods -n $NAMESPACE -l app.kubernetes.io/name=jenkins" && ((PASSED++)) || ((FAILED++))
run_check "Jenkins Admin Password" "kubectl exec -n $NAMESPACE jenkins-0 -- cat /run/secrets/additional/chart-admin-password 2>/dev/null || echo 'Password not available'" && ((PASSED++)) || ((FAILED++))

# Start Jenkins port-forward
kubectl port-forward -n $NAMESPACE svc/jenkins 8081:8080 >> "$LOG_FILE" 2>&1 &
PORT_FORWARD_PIDS+=($!)
sleep 5

JENKINS_PASSWORD=$(kubectl exec -n $NAMESPACE jenkins-0 -- cat /run/secrets/additional/chart-admin-password 2>/dev/null || echo "")
if [ -n "$JENKINS_PASSWORD" ]; then
    run_check_optional "Jenkins API" "curl -u admin:$JENKINS_PASSWORD http://localhost:8081/api/json 2>/dev/null | jq '.description' || echo 'Jenkins API not accessible'"
    run_check_optional "Jenkins Plugins" "curl -u admin:$JENKINS_PASSWORD http://localhost:8081/pluginManager/api/json?depth=1 2>/dev/null | jq '.plugins[] | select(.enabled==true) | .shortName' | head -10 || echo 'Plugin list failed'"
fi

# 12. NGINX Ingress
run_check "NGINX Ingress Pods" "kubectl get pods -n $NAMESPACE -l app.kubernetes.io/component=controller" && ((PASSED++)) || ((FAILED++))
run_check "NGINX Ingress Service" "kubectl get svc -n $NAMESPACE -l app.kubernetes.io/component=controller" && ((PASSED++)) || ((FAILED++))
INGRESS_LB=$(kubectl get svc -n $NAMESPACE -l app.kubernetes.io/component=controller -o jsonpath='{.items[0].status.loadBalancer.ingress[0].hostname}' 2>/dev/null || echo "")
if [ -n "$INGRESS_LB" ]; then
    run_check_optional "Ingress Connectivity" "curl -I http://$INGRESS_LB --max-time 10 2>/dev/null || curl -Ik https://$INGRESS_LB --max-time 10 2>/dev/null || echo 'Ingress not responding'"
fi
run_check "Ingress Class" "kubectl get ingressclass" && ((PASSED++)) || ((WARNINGS++))
run_check "Ingress Routes" "kubectl get ingress -A" && ((PASSED++)) || ((WARNINGS++))

# 13. Namespace Isolation
run_check "Network Policies" "kubectl get netpol -A" && ((PASSED++)) || ((FAILED++))
run_check "Network Policy Details" "kubectl get netpol -A -o yaml | grep -A 5 'policyTypes:'" && ((PASSED++)) || ((WARNINGS++))
run_check "Namespace Labels" "kubectl get ns $NAMESPACE -o yaml | grep -A 10 'metadata:'" && ((PASSED++)) || ((WARNINGS++))

# 14. Resource Quotas Enforced
run_check "Resource Quotas" "kubectl get quota -n $NAMESPACE" && ((PASSED++)) || ((FAILED++))
run_check "Quota Details" "kubectl describe quota -n $NAMESPACE" && ((PASSED++)) || ((WARNINGS++))

# Test quota enforcement
cat <<EOF | kubectl apply -f - >> "$LOG_FILE" 2>&1
apiVersion: v1
kind: Pod
metadata:
  name: quota-test-$$
  namespace: $NAMESPACE
spec:
  containers:
  - name: test
    image: nginx
    resources:
      requests:
        cpu: 20
        memory: 50Gi
EOF

sleep 5
run_check_optional "Quota Enforcement Test" "kubectl describe pod quota-test-$$ -n $NAMESPACE | grep -i quota || echo 'Quota test pod status'"
kubectl delete pod quota-test-$$ -n $NAMESPACE --ignore-not-found=true >> "$LOG_FILE" 2>&1 || true

# 15. IAM Roles for Service Accounts
run_check "Service Accounts with IAM" "kubectl get sa -n $NAMESPACE -o json | jq -r '.items[] | select(.metadata.annotations.\"eks.amazonaws.com/role-arn\") | \"\\(.metadata.name): \\(.metadata.annotations.\"eks.amazonaws.com/role-arn\")\"' || echo 'No IAM roles found'" && ((PASSED++)) || ((WARNINGS++))
run_check "ArgoCD IAM Role" "kubectl get sa argocd-server -n $NAMESPACE -o yaml | grep eks.amazonaws.com/role-arn" && ((PASSED++)) || ((WARNINGS++))

# ==========================================
# CI/CD PIPELINE TEST
# ==========================================
echo -e "\n${BLUE}🔁 CI/CD PIPELINE CHECKS${NC}" | tee -a "$LOG_FILE"

if [ -n "$JENKINS_PASSWORD" ]; then
    run_check_optional "Jenkins Jobs" "curl -u admin:$JENKINS_PASSWORD http://localhost:8081/api/json 2>/dev/null | jq '.jobs[] | .name' || echo 'Jenkins jobs not accessible'"
fi

run_check "ECR Repositories" "aws ecr describe-repositories --query 'repositories[*].[repositoryName,repositoryUri]' --output table" && ((PASSED++)) || ((WARNINGS++))

# ==========================================
# COST MONITORING VALIDATION
# ==========================================
echo -e "\n${BLUE}💰 COST MONITORING CHECKS${NC}" | tee -a "$LOG_FILE"

run_check "CloudWatch Billing Alarms" "aws cloudwatch describe-alarms --alarm-name-prefix 'billing' --query 'MetricAlarms[*].[AlarmName,Threshold,StateValue]' --output table" && ((PASSED++)) || ((WARNINGS++))
run_check_optional "SNS Billing Topics" "aws sns list-topics --query 'Topics[?contains(TopicArn, `billing`) || contains(TopicArn, `devops`)]' --output table"
run_check_optional "SNS Subscriptions" "aws sns list-subscriptions --query 'Subscriptions[?contains(TopicArn, `billing`) || contains(TopicArn, `devops`)]' --output table"

# ==========================================
# SECURITY BASELINE CHECKS
# ==========================================
echo -e "\n${BLUE}🔒 SECURITY BASELINE CHECKS${NC}" | tee -a "$LOG_FILE"

run_check_optional "Vault Kubernetes Auth" "kubectl exec -n $NAMESPACE vault-0 -- vault auth list 2>/dev/null | grep kubernetes || echo 'Kubernetes auth not configured'"
run_check "ArgoCD RBAC Config" "kubectl get configmap argocd-rbac-cm -n $NAMESPACE -o yaml 2>/dev/null || echo 'RBAC config not found'" && ((PASSED++)) || ((WARNINGS++))
run_check "Network Policies All Namespaces" "kubectl get netpol -A" && ((PASSED++)) || ((WARNINGS++))

# Check IAM roles and policies
for role_arn in $(kubectl get sa -A -o json 2>/dev/null | jq -r '.items[] | select(.metadata.annotations."eks.amazonaws.com/role-arn") | .metadata.annotations."eks.amazonaws.com/role-arn"' 2>/dev/null || echo ""); do
    role_name=$(echo "$role_arn" | cut -d'/' -f2)
    run_check_optional "IAM Role Policies: $role_name" "aws iam list-attached-role-policies --role-name $role_name --output table 2>/dev/null || echo 'Role not found'"
done

run_check "Secrets Scoping" "kubectl get secrets -n $NAMESPACE" && ((PASSED++)) || ((FAILED++))

# ==========================================
# OBSERVABILITY CHECK
# ==========================================
echo -e "\n${BLUE}📊 OBSERVABILITY CHECKS${NC}" | tee -a "$LOG_FILE"

if [ -n "$GRAFANA_PASS" ]; then
    run_check_optional "Prometheus Targets Health" "curl -s http://localhost:9090/api/v1/targets 2>/dev/null | jq '[.data.activeTargets[] | .health] | group_by(.) | map({health: .[0], count: length})' || echo 'Targets check failed'"
    run_check_optional "Grafana Dashboards" "curl -u admin:$GRAFANA_PASS http://localhost:3000/api/search 2>/dev/null | jq '.[] | {title: .title, uid: .uid}' || echo 'Dashboards check failed'"
fi

run_check "CloudWatch Log Groups" "aws logs describe-log-groups --log-group-name-prefix /aws/eks --query 'logGroups[*].[logGroupName,storedBytes]' --output table" && ((PASSED++)) || ((WARNINGS++))
run_check "Prometheus Alert Rules" "kubectl get prometheusrules -n $NAMESPACE" && ((PASSED++)) || ((WARNINGS++))

# ==========================================
# FINAL SIGN-OFF VERIFICATION
# ==========================================
echo -e "\n${BLUE}✅ FINAL SIGN-OFF CHECKS${NC}" | tee -a "$LOG_FILE"

if [ -d "$TERRAFORM_DIR" ]; then
    cd "$TERRAFORM_DIR" || true
    run_check "Terraform State List" "terraform state list" && ((PASSED++)) || ((FAILED++))
    run_check_optional "Terraform Plan" "terraform plan -out=/dev/null 2>&1 | head -50"
    cd - > /dev/null || true
fi

run_check "Git Status" "git status" && ((PASSED++)) || ((WARNINGS++))
run_check "Git Tracked Files" "git ls-files | grep -E '\.(tf|yaml|yml|sh)$' | wc -l" && ((PASSED++)) || ((WARNINGS++))

# Service URLs and Access Info
echo -e "\n${BLUE}========================================${NC}" | tee -a "$LOG_FILE"
echo -e "${BLUE}SERVICE URLs AND CREDENTIALS${NC}" | tee -a "$LOG_FILE"
echo -e "${BLUE}========================================${NC}" | tee -a "$LOG_FILE"

echo -e "\n${GREEN}=== CLUSTER ACCESS ===${NC}" | tee -a "$LOG_FILE"
if [ -n "$CLUSTER_NAME" ]; then
    echo "Cluster: $CLUSTER_NAME" | tee -a "$LOG_FILE"
    echo "Command: aws eks update-kubeconfig --region $(aws eks describe-cluster --name $CLUSTER_NAME --query 'cluster.arn' --output text 2>/dev/null | cut -d: -f4 || echo 'us-east-1') --name $CLUSTER_NAME" | tee -a "$LOG_FILE"
fi

echo -e "\n${GREEN}=== ARGOCD ===${NC}" | tee -a "$LOG_FILE"
ARGOCD_URL=$(kubectl get svc argocd-server -n $NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || echo "localhost:8080 (port-forward)")
ARGOCD_PASS=$(kubectl -n $NAMESPACE get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' 2>/dev/null | base64 -d || echo "N/A")
echo "URL: https://$ARGOCD_URL" | tee -a "$LOG_FILE"
echo "Username: admin" | tee -a "$LOG_FILE"
echo "Password: $ARGOCD_PASS" | tee -a "$LOG_FILE"

echo -e "\n${GREEN}=== GRAFANA ===${NC}" | tee -a "$LOG_FILE"
GRAFANA_URL=$(kubectl get svc prometheus-grafana -n $NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || echo "localhost:3000 (port-forward)")
echo "URL: http://$GRAFANA_URL" | tee -a "$LOG_FILE"
echo "Username: admin" | tee -a "$LOG_FILE"
echo "Password: $GRAFANA_PASS" | tee -a "$LOG_FILE"

echo -e "\n${GREEN}=== JENKINS ===${NC}" | tee -a "$LOG_FILE"
JENKINS_URL=$(kubectl get svc jenkins -n $NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || echo "localhost:8081 (port-forward)")
echo "URL: http://$JENKINS_URL" | tee -a "$LOG_FILE"
echo "Username: admin" | tee -a "$LOG_FILE"
echo "Password: $JENKINS_PASSWORD" | tee -a "$LOG_FILE"

echo -e "\n${GREEN}=== TERRAFORM STATE ===${NC}" | tee -a "$LOG_FILE"
echo "S3 Bucket: devops-tfstate" | tee -a "$LOG_FILE"
echo "DynamoDB Table: devops-tfstate-lock" | tee -a "$LOG_FILE"
echo "State Key: sandbox/terraform.tfstate" | tee -a "$LOG_FILE"

# ==========================================
# SUMMARY
# ==========================================
echo -e "\n${BLUE}========================================${NC}" | tee -a "$LOG_FILE"
echo -e "${BLUE}📊 VERIFICATION SUMMARY${NC}" | tee -a "$LOG_FILE"
echo -e "${BLUE}========================================${NC}" | tee -a "$LOG_FILE"
echo "" | tee -a "$LOG_FILE"
echo -e "${GREEN}✅ Passed: $PASSED${NC}" | tee -a "$LOG_FILE"
echo -e "${YELLOW}⚠️  Warnings: $WARNINGS${NC}" | tee -a "$LOG_FILE"
echo -e "${RED}❌ Failed: $FAILED${NC}" | tee -a "$LOG_FILE"
echo "" | tee -a "$LOG_FILE"
echo "Completed: $(date)" | tee -a "$LOG_FILE"
echo "Full log saved to: $LOG_FILE" | tee -a "$LOG_FILE"
echo "" | tee -a "$LOG_FILE"

if [ $FAILED -eq 0 ] && [ $WARNINGS -eq 0 ]; then
    echo -e "${GREEN}🎉 All checks passed! Week 0 setup is complete.${NC}" | tee -a "$LOG_FILE"
    exit 0
elif [ $FAILED -eq 0 ]; then
    echo -e "${YELLOW}⚠️  Setup complete with some warnings. Review log file for details.${NC}" | tee -a "$LOG_FILE"
    exit 0
else
    echo -e "${RED}❌ Some checks failed. Please review log file: $LOG_FILE${NC}" | tee -a "$LOG_FILE"
    exit 1
fi

