#!/bin/bash
# Week 0 Diagnostic Script
# Runs all verification commands and saves raw output to file
# Shows failures visibly and validates expected resource counts

set +e  # Don't exit on errors - continue through all checks

# Configuration
LOG_FILE="week0-diagnostic-$(date +%Y%m%d-%H%M%S).log"
NAMESPACE="base-services"
TERRAFORM_DIR="terraform/environments/sandbox"
PORT_FORWARD_PIDS=()
FAILED_CHECKS=()

# Colors for terminal output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Cleanup function - improved to catch all port-forward processes
cleanup() {
    echo "" >> "$LOG_FILE"
    echo "========================================" >> "$LOG_FILE"
    echo "Cleaning up background processes..." >> "$LOG_FILE"
    
    # Kill tracked PIDs
    for pid in "${PORT_FORWARD_PIDS[@]}"; do
        if ps -p $pid > /dev/null 2>&1; then
            kill $pid 2>/dev/null || true
            echo "Killed port-forward PID: $pid" >> "$LOG_FILE"
        fi
    done
    
    # Find and kill any remaining port-forward processes
    local remaining_pids=$(ps aux | grep "[k]ubectl port-forward" | awk '{print $2}' || echo "")
    if [ -n "$remaining_pids" ]; then
        echo "$remaining_pids" | xargs kill 2>/dev/null || true
        echo "Killed remaining port-forward processes" >> "$LOG_FILE"
    fi
    
    # Double-check with pkill
    pkill -f "kubectl port-forward" 2>/dev/null || true
    
    # Wait a moment for processes to die
    sleep 2
    
    # Verify cleanup
    local still_running=$(ps aux | grep "[k]ubectl port-forward" | wc -l || echo "0")
    if [ "$still_running" -gt 0 ]; then
        echo "WARNING: Some port-forward processes may still be running" >> "$LOG_FILE"
    else
        echo "All port-forward processes cleaned up" >> "$LOG_FILE"
    fi
    
    echo "Cleanup complete" >> "$LOG_FILE"
}

trap cleanup EXIT

# Function to check pod readiness with timeout
check_pod_ready() {
    local namespace="$1"
    local selector="$2"
    local timeout="${3:-300}"  # Default 5 minutes
    local count="${4:-1}"      # Expected pod count
    
    local elapsed=0
    local interval=5
    local max_attempts=$((timeout / interval))
    local attempt=0
    
    echo -e "${YELLOW}   Checking pod readiness (timeout: ${timeout}s, max attempts: ${max_attempts})...${NC}" | tee -a "$LOG_FILE"
    
    while [ $elapsed -lt $timeout ] && [ $attempt -lt $max_attempts ]; do
        attempt=$((attempt + 1))
        
        # Check if pods exist at all
        local total_count=$(timeout 10 kubectl get pods -n "$namespace" -l "$selector" --no-headers 2>/dev/null | wc -l || echo "0")
        
        if [ "$total_count" -eq 0 ]; then
            if [ $((attempt % 6)) -eq 0 ]; then  # Show progress every 30 seconds
                echo -e "${YELLOW}   Attempt $attempt/$max_attempts: No pods found yet...${NC}" | tee -a "$LOG_FILE"
            fi
            sleep $interval
            elapsed=$((elapsed + interval))
            continue
        fi
        
        # Check ready pods
        local ready_count=$(timeout 10 kubectl get pods -n "$namespace" -l "$selector" -o jsonpath='{.items[?(@.status.phase=="Running")].metadata.name}' 2>/dev/null | wc -w || echo "0")
        
        if [ $((attempt % 6)) -eq 0 ]; then  # Show progress every 30 seconds
            echo -e "${YELLOW}   Attempt $attempt/$max_attempts: Ready: $ready_count/$total_count (need: $count)${NC}" | tee -a "$LOG_FILE"
        fi
        
        if [ "$ready_count" -ge "$count" ] && [ "$total_count" -ge "$count" ]; then
            echo -e "${GREEN}   ✓ Pods ready: $ready_count/$total_count${NC}" | tee -a "$LOG_FILE"
            return 0
        fi
        
        sleep $interval
        elapsed=$((elapsed + interval))
    done
    
    echo -e "${RED}   ✗ Timeout reached: Pods not ready after ${timeout}s${NC}" | tee -a "$LOG_FILE"
    return 1
}

# Function to validate resource count
validate_count() {
    local resource_type="$1"
    local namespace="$2"
    local selector="$3"
    local expected_min="$4"
    local expected_max="${5:-999}"  # Optional max, default high number
    
    local actual_count=$(timeout 10 kubectl get "$resource_type" -n "$namespace" -l "$selector" --no-headers 2>/dev/null | wc -l || echo "0")
    
    if [ "$actual_count" -ge "$expected_min" ] && [ "$actual_count" -le "$expected_max" ]; then
        echo -e "${GREEN}✓${NC} $resource_type count: $actual_count (expected: $expected_min-$expected_max)" | tee -a "$LOG_FILE"
        return 0
    else
        echo -e "${RED}✗ FAILED${NC} $resource_type count: $actual_count (expected: $expected_min-$expected_max)" | tee -a "$LOG_FILE"
        FAILED_CHECKS+=("$resource_type count mismatch")
        return 1
    fi
}

# Function to run command and log output with failure detection
run_cmd() {
    local section="$1"
    local command="$2"
    local check_expected="${3:-}"  # Optional: expected output pattern or count
    local timeout_val="${4:-60}"   # Optional: timeout in seconds (default 60)
    
    # Show progress on terminal
    echo -e "${YELLOW}[RUNNING]${NC} $section..." | tee -a "$LOG_FILE"
    
    echo "" >> "$LOG_FILE"
    echo "========================================" >> "$LOG_FILE"
    echo "SECTION: $section" >> "$LOG_FILE"
    echo "COMMAND: $command" >> "$LOG_FILE"
    echo "TIMEOUT: ${timeout_val}s" >> "$LOG_FILE"
    echo "========================================" >> "$LOG_FILE"
    echo "" >> "$LOG_FILE"
    
    # Run command with timeout and capture exit code
    timeout $timeout_val bash -c "$command" >> "$LOG_FILE" 2>&1
    local exit_code=$?
    
    # Check for failure patterns in output if specified
    if [ -n "$check_expected" ]; then
        if ! grep -qi "$check_expected" "$LOG_FILE" 2>/dev/null; then
            echo -e "${RED}✗ FAILED${NC} $section - Expected pattern '$check_expected' not found" | tee -a "$LOG_FILE"
            FAILED_CHECKS+=("$section: Expected pattern not found")
        fi
    fi
    
    # Show failure on terminal if command failed
    if [ $exit_code -ne 0 ]; then
        echo -e "${RED}✗ FAILED${NC} $section (exit code: $exit_code)" | tee -a "$LOG_FILE"
        FAILED_CHECKS+=("$section: Command failed with exit code $exit_code")
    else
        echo -e "${GREEN}✓${NC} $section completed" | tee -a "$LOG_FILE"
    fi
    
    echo "" >> "$LOG_FILE"
    echo "--- End of command output ---" >> "$LOG_FILE"
    return $exit_code
}

# Start logging
echo "========================================" > "$LOG_FILE"
echo "Week 0 Diagnostic Script" >> "$LOG_FILE"
echo "Started: $(date)" >> "$LOG_FILE"
echo "Log file: $LOG_FILE" >> "$LOG_FILE"
echo "========================================" >> "$LOG_FILE"

# Show progress on terminal
echo "Running Week 0 diagnostics..."
echo "Output will be saved to: $LOG_FILE"
echo ""

# ==========================================
# INFRASTRUCTURE HEALTH
# ==========================================
echo "Checking infrastructure health..."

run_cmd "EKS Cluster Nodes" "kubectl get nodes" "" 30
run_cmd "EKS Nodes Detailed" "kubectl get nodes -o wide" "" 30
run_cmd "Node Details" "kubectl describe nodes" "" 60
run_cmd "Cluster Info" "kubectl cluster-info" "" 30

CLUSTER_NAME=$(timeout 10 kubectl config current-context 2>/dev/null | cut -d'/' -f2 || echo "")
if [ -n "$CLUSTER_NAME" ]; then
    run_cmd "Cluster Endpoint" "aws eks describe-cluster --name $CLUSTER_NAME --query 'cluster.endpoint' --output text" "" 30
    run_cmd "Cluster Details" "aws eks describe-cluster --name $CLUSTER_NAME" "" 30
fi

# VPC Setup
if [ -d "$TERRAFORM_DIR" ]; then
    cd "$TERRAFORM_DIR" || true
    VPC_ID=$(timeout 10 terraform output -raw vpc_id 2>/dev/null || echo "")
    cd - > /dev/null || true
    
    if [ -n "$VPC_ID" ]; then
        run_cmd "VPC Details" "aws ec2 describe-vpcs --vpc-ids $VPC_ID --query 'Vpcs[0]' --output json" "" 30
        run_cmd "VPC Subnets" "aws ec2 describe-subnets --filters \"Name=vpc-id,Values=$VPC_ID\" --output json" "" 30
        run_cmd "NAT Gateways" "aws ec2 describe-nat-gateways --filter \"Name=vpc-id,Values=$VPC_ID\" --output json" "" 30
        run_cmd "Route Tables" "aws ec2 describe-route-tables --filters \"Name=vpc-id,Values=$VPC_ID\" --output json" "" 30
        run_cmd "Internet Gateways" "aws ec2 describe-internet-gateways --filters \"Name=attachment.vpc-id,Values=$VPC_ID\" --output json" "" 30
    fi
fi

# Internet Access Test
run_cmd "Internet Access Test" "kubectl run test-internet-$$ --image=curlimages/curl --rm -i --restart=Never --timeout=20s -- curl -s --max-time 5 ifconfig.me || echo 'Test pod failed or timed out'" "" 45
run_cmd "DNS Resolution Test" "kubectl run test-dns-$$ --image=busybox --rm -i --restart=Never --timeout=20s -- nslookup google.com || echo 'DNS test failed or timed out'" "" 45
timeout 10 kubectl delete pod test-internet-$$ test-dns-$$ --ignore-not-found=true >> "$LOG_FILE" 2>&1 || true

# Karpenter
echo -e "${YELLOW}Checking Karpenter pod readiness...${NC}"
# First check if Karpenter is even installed
KARPENTER_EXISTS=$(timeout 10 kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=karpenter --no-headers 2>/dev/null | wc -l || echo "0")
if [ "$KARPENTER_EXISTS" -eq 0 ]; then
    echo -e "${YELLOW}⚠️  Karpenter not installed - skipping readiness check${NC}" | tee -a "$LOG_FILE"
else
    if check_pod_ready "$NAMESPACE" "app.kubernetes.io/name=karpenter" 60 1; then
        echo -e "${GREEN}✓ Karpenter pod is ready${NC}" | tee -a "$LOG_FILE"
    else
        echo -e "${YELLOW}⚠️  Karpenter pod not ready (may still be starting)${NC}" | tee -a "$LOG_FILE"
        FAILED_CHECKS+=("Karpenter pod not ready")
    fi
fi

validate_count "pods" "$NAMESPACE" "app.kubernetes.io/name=karpenter" 0 3

run_cmd "Karpenter Pods" "kubectl get pods -n $NAMESPACE -l app.kubernetes.io/name=karpenter -o wide" "" 30
run_cmd "Karpenter Logs" "kubectl logs -n $NAMESPACE -l app.kubernetes.io/name=karpenter --tail=100" "" 30
run_cmd "Karpenter NodePool" "kubectl get nodepool -o yaml" "" 30
run_cmd "Karpenter EC2NodeClass" "kubectl get ec2nodeclass -o yaml" "" 30
run_cmd "Karpenter Events" "kubectl get events -n $NAMESPACE --field-selector involvedObject.name=karpenter --sort-by='.lastTimestamp' | tail -20" "" 30

# Cluster Autoscaler (if used)
echo -e "${YELLOW}Checking for Cluster Autoscaler...${NC}"
AUTOSCALER_PODS=$(timeout 10 kubectl get pods -A -l app=cluster-autoscaler --no-headers 2>/dev/null | wc -l || echo "0")
if [ "$AUTOSCALER_PODS" -gt 0 ]; then
    echo -e "${GREEN}✓ Cluster Autoscaler found ($AUTOSCALER_PODS pod(s))${NC}" | tee -a "$LOG_FILE"
    run_cmd "Cluster Autoscaler Pods" "kubectl get pods -A -l app=cluster-autoscaler -o wide" "" 30
    run_cmd "Cluster Autoscaler Logs" "kubectl logs -A -l app=cluster-autoscaler --tail=50" "" 30
    run_cmd "Cluster Autoscaler Config" "kubectl get deployment -A -l app=cluster-autoscaler -o yaml" "" 30
else
    echo -e "${YELLOW}⚠️  Cluster Autoscaler not found (may be using Karpenter only)${NC}" | tee -a "$LOG_FILE"
fi

# Test Karpenter provisioning
cat <<EOF | timeout 30 kubectl apply -f - >> "$LOG_FILE" 2>&1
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
run_cmd "Karpenter Test Pod Status" "kubectl get pod karpenter-test-$$ -o yaml" "" 30
run_cmd "Karpenter Nodes" "kubectl get nodes -l karpenter.sh/nodepool=default -o wide" "" 30
timeout 10 kubectl delete pod karpenter-test-$$ --ignore-not-found=true >> "$LOG_FILE" 2>&1 || true

# Spot Instances
run_cmd "Spot Instances" "aws ec2 describe-instances --filters \"Name=instance-lifecycle,Values=spot\" \"Name=instance-state-name,Values=running\" --output json" "" 30
run_cmd "Spot Instance Requests" "aws ec2 describe-spot-instance-requests --filters \"Name=state,Values=active,open\" --output json" "" 30
run_cmd "Node Labels" "kubectl get nodes --show-labels" "" 30

# Terraform State
if [ -d "$TERRAFORM_DIR" ]; then
    cd "$TERRAFORM_DIR" || true
    run_cmd "Terraform Backend Config" "cat main.tf | grep -A 10 'backend'" "" 10
    run_cmd "S3 State Files" "aws s3 ls s3://devops-tfstate/ --recursive 2>&1" "" 30
    run_cmd "S3 Bucket Encryption" "aws s3api get-bucket-encryption --bucket devops-tfstate --output json 2>&1" "" 30
    run_cmd "S3 Bucket Versioning" "aws s3api get-bucket-versioning --bucket devops-tfstate --output json 2>&1" "" 30
    run_cmd "DynamoDB Lock Table" "aws dynamodb describe-table --table-name devops-tfstate-lock --output json 2>&1" "" 30
    run_cmd "DynamoDB Point-in-Time Recovery" "aws dynamodb describe-continuous-backups --table-name devops-tfstate-lock --output json 2>&1" "" 30
    run_cmd "Terraform State List" "terraform state list 2>&1" "" 60
    run_cmd "Local State Files" "ls -la *.tfstate* 2>&1"
    cd - > /dev/null || true
fi

# ==========================================
# BASE SERVICES OPERATIONAL
# ==========================================
echo "Checking base services..."

run_cmd "All Pods in base-services" "kubectl get pods -n $NAMESPACE -o wide" "" 30
run_cmd "All Services in base-services" "kubectl get svc -n $NAMESPACE" "" 30
run_cmd "All Deployments in base-services" "kubectl get deployments -n $NAMESPACE" "" 30

# ArgoCD
echo -e "${YELLOW}Checking ArgoCD pod readiness...${NC}"
ARGOCD_EXISTS=$(timeout 10 kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=argocd-server --no-headers 2>/dev/null | wc -l || echo "0")
if [ "$ARGOCD_EXISTS" -eq 0 ]; then
    echo -e "${YELLOW}⚠️  ArgoCD not installed - skipping readiness check${NC}" | tee -a "$LOG_FILE"
else
    if check_pod_ready "$NAMESPACE" "app.kubernetes.io/name=argocd-server" 60 1; then
        echo -e "${GREEN}✓ ArgoCD pods are ready${NC}" | tee -a "$LOG_FILE"
    else
        echo -e "${YELLOW}⚠️  ArgoCD pods not ready (may still be starting)${NC}" | tee -a "$LOG_FILE"
        FAILED_CHECKS+=("ArgoCD pods not ready")
    fi
fi

validate_count "pods" "$NAMESPACE" "app.kubernetes.io/name=argocd-server" 1 10

run_cmd "ArgoCD Pods" "kubectl get pods -n $NAMESPACE -l app.kubernetes.io/name=argocd-server -o yaml" "" 30
run_cmd "ArgoCD Services" "kubectl get svc -n $NAMESPACE | grep argocd" "" 30
run_cmd "ArgoCD Admin Secret" "kubectl get secret argocd-initial-admin-secret -n $NAMESPACE -o yaml" "" 30
run_cmd "ArgoCD Applications" "kubectl get applications -n $NAMESPACE -o yaml" "" 30
run_cmd "ArgoCD Application Status" "kubectl get applications -n $NAMESPACE -o json" "" 30

# Start ArgoCD port-forward for API
kubectl port-forward svc/argocd-server -n $NAMESPACE 8080:443 >> "$LOG_FILE" 2>&1 &
ARGOCD_PF_PID=$!
PORT_FORWARD_PIDS+=($ARGOCD_PF_PID)
sleep 5

# Check if port-forward is actually running
if ! ps -p $ARGOCD_PF_PID > /dev/null 2>&1; then
    echo -e "${RED}✗ FAILED: ArgoCD port-forward did not start${NC}" | tee -a "$LOG_FILE"
    FAILED_CHECKS+=("ArgoCD port-forward failed")
else
    # Verify port-forward is actually listening on the port
    if ps -ef | grep '[k]ubectl port-forward' | grep -q '8080:443'; then
        echo -e "${GREEN}✓ ArgoCD port-forward running (PID: $ARGOCD_PF_PID, port 8080:443 active)${NC}" | tee -a "$LOG_FILE"
    else
        echo -e "${YELLOW}⚠️  ArgoCD port-forward PID exists but port 8080:443 may not be active${NC}" | tee -a "$LOG_FILE"
        FAILED_CHECKS+=("ArgoCD port-forward port not active")
    fi
fi

# Try ArgoCD CLI from local machine first, then fall back to pod
if command -v argocd &> /dev/null; then
    ARGOCD_PASS=$(timeout 10 kubectl -n $NAMESPACE get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' 2>/dev/null | base64 -d || echo "")
    if [ -n "$ARGOCD_PASS" ]; then
        run_cmd "ArgoCD CLI Version (local)" "argocd version --client 2>&1 || echo 'ArgoCD CLI version check failed'" "" 10
        run_cmd "ArgoCD CLI Login Test" "echo '$ARGOCD_PASS' | argocd login localhost:8080 --username admin --password-stdin --insecure --grpc-web 2>&1 || echo 'ArgoCD login failed'" "" 30
    fi
else
    run_cmd "ArgoCD CLI Version (pod fallback)" "kubectl exec -n $NAMESPACE -l app.kubernetes.io/name=argocd-server -- argocd version --client 2>&1 || echo 'ArgoCD CLI not available in pod or locally'" "" 30
fi

# Vault
echo -e "${YELLOW}Checking Vault pod readiness...${NC}"
VAULT_EXISTS=$(timeout 10 kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=vault --no-headers 2>/dev/null | wc -l || echo "0")
if [ "$VAULT_EXISTS" -eq 0 ]; then
    echo -e "${YELLOW}⚠️  Vault not installed - skipping readiness check${NC}" | tee -a "$LOG_FILE"
else
    if check_pod_ready "$NAMESPACE" "app.kubernetes.io/name=vault" 60 1; then
        echo -e "${GREEN}✓ Vault pod is ready${NC}" | tee -a "$LOG_FILE"
    else
        echo -e "${YELLOW}⚠️  Vault pod not ready (may still be starting)${NC}" | tee -a "$LOG_FILE"
        FAILED_CHECKS+=("Vault pod not ready")
    fi
fi

validate_count "pods" "$NAMESPACE" "app.kubernetes.io/name=vault" 1 3

run_cmd "Vault Pods" "kubectl get pods -n $NAMESPACE -l app.kubernetes.io/name=vault -o yaml" "" 30
run_cmd "Vault Status" "kubectl exec -n $NAMESPACE vault-0 -- vault status 2>&1" "Initialized\|Sealed\|Unsealed" 30
run_cmd "Vault Auth List" "kubectl exec -n $NAMESPACE vault-0 -- vault auth list 2>&1" "" 30
run_cmd "Vault Kubernetes Auth Config" "kubectl exec -n $NAMESPACE vault-0 -- vault read auth/kubernetes/config 2>&1" "" 30
run_cmd "Vault Logs" "kubectl logs -n $NAMESPACE vault-0 --tail=100" "" 30
run_cmd "Vault PVC" "kubectl get pvc -n $NAMESPACE | grep vault" "" 30

# Prometheus
echo -e "${YELLOW}Checking Prometheus pod readiness...${NC}"
PROM_EXISTS=$(timeout 10 kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=prometheus --no-headers 2>/dev/null | wc -l || echo "0")
if [ "$PROM_EXISTS" -eq 0 ]; then
    echo -e "${YELLOW}⚠️  Prometheus not installed - skipping readiness check${NC}" | tee -a "$LOG_FILE"
else
    if check_pod_ready "$NAMESPACE" "app.kubernetes.io/name=prometheus" 60 1; then
        echo -e "${GREEN}✓ Prometheus pods are ready${NC}" | tee -a "$LOG_FILE"
    else
        echo -e "${YELLOW}⚠️  Prometheus pods not ready (may still be starting)${NC}" | tee -a "$LOG_FILE"
        FAILED_CHECKS+=("Prometheus pods not ready")
    fi
fi

validate_count "pods" "$NAMESPACE" "app.kubernetes.io/name=prometheus" 1 5

run_cmd "Prometheus Pods" "kubectl get pods -n $NAMESPACE -l app.kubernetes.io/name=prometheus -o yaml" "" 30
run_cmd "Prometheus Services" "kubectl get svc -n $NAMESPACE | grep prometheus" "" 30
run_cmd "Prometheus PVC" "kubectl get pvc -n $NAMESPACE | grep prometheus" "" 30

# Start Prometheus port-forward
kubectl port-forward -n $NAMESPACE svc/prometheus-kube-prometheus-prometheus 9090:9090 >> "$LOG_FILE" 2>&1 &
PROM_PF_PID=$!
PORT_FORWARD_PIDS+=($PROM_PF_PID)
sleep 5

if ! ps -p $PROM_PF_PID > /dev/null 2>&1; then
    echo -e "${RED}✗ FAILED: Prometheus port-forward did not start${NC}" | tee -a "$LOG_FILE"
    FAILED_CHECKS+=("Prometheus port-forward failed")
else
    if ps -ef | grep '[k]ubectl port-forward' | grep -q '9090:9090'; then
        echo -e "${GREEN}✓ Prometheus port-forward running (PID: $PROM_PF_PID, port 9090:9090 active)${NC}" | tee -a "$LOG_FILE"
    else
        echo -e "${YELLOW}⚠️  Prometheus port-forward PID exists but port 9090:9090 may not be active${NC}" | tee -a "$LOG_FILE"
        FAILED_CHECKS+=("Prometheus port-forward port not active")
    fi
fi

run_cmd "Prometheus Targets" "curl -s --max-time 10 http://localhost:9090/api/v1/targets 2>&1" "" 15
run_cmd "Prometheus Query Up" "curl -s --max-time 10 http://localhost:9090/api/v1/query?query=up 2>&1" "" 15
run_cmd "Prometheus Alerts" "curl -s --max-time 10 http://localhost:9090/api/v1/alerts 2>&1" "" 15
run_cmd "ServiceMonitors" "kubectl get servicemonitors -A -o yaml" "" 30

# Grafana
echo -e "${YELLOW}Checking Grafana pod readiness...${NC}"
GRAFANA_EXISTS=$(timeout 10 kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=grafana --no-headers 2>/dev/null | wc -l || echo "0")
if [ "$GRAFANA_EXISTS" -eq 0 ]; then
    echo -e "${YELLOW}⚠️  Grafana not installed - skipping readiness check${NC}" | tee -a "$LOG_FILE"
else
    if check_pod_ready "$NAMESPACE" "app.kubernetes.io/name=grafana" 60 1; then
        echo -e "${GREEN}✓ Grafana pod is ready${NC}" | tee -a "$LOG_FILE"
    else
        echo -e "${YELLOW}⚠️  Grafana pod not ready (may still be starting)${NC}" | tee -a "$LOG_FILE"
        FAILED_CHECKS+=("Grafana pod not ready")
    fi
fi

validate_count "pods" "$NAMESPACE" "app.kubernetes.io/name=grafana" 1 3

run_cmd "Grafana Pods" "kubectl get pods -n $NAMESPACE -l app.kubernetes.io/name=grafana -o yaml" "" 30
run_cmd "Grafana Services" "kubectl get svc -n $NAMESPACE | grep grafana" "" 30
run_cmd "Grafana Admin Secret" "kubectl get secret prometheus-grafana -n $NAMESPACE -o yaml" "" 30

# Start Grafana port-forward
kubectl port-forward -n $NAMESPACE svc/prometheus-grafana 3000:80 >> "$LOG_FILE" 2>&1 &
GRAFANA_PF_PID=$!
PORT_FORWARD_PIDS+=($GRAFANA_PF_PID)
sleep 5

if ! ps -p $GRAFANA_PF_PID > /dev/null 2>&1; then
    echo -e "${RED}✗ FAILED: Grafana port-forward did not start${NC}" | tee -a "$LOG_FILE"
    FAILED_CHECKS+=("Grafana port-forward failed")
else
    if ps -ef | grep '[k]ubectl port-forward' | grep -q '3000:80'; then
        echo -e "${GREEN}✓ Grafana port-forward running (PID: $GRAFANA_PF_PID, port 3000:80 active)${NC}" | tee -a "$LOG_FILE"
    else
        echo -e "${YELLOW}⚠️  Grafana port-forward PID exists but port 3000:80 may not be active${NC}" | tee -a "$LOG_FILE"
        FAILED_CHECKS+=("Grafana port-forward port not active")
    fi
fi

GRAFANA_PASS=$(timeout 10 kubectl get secret -n $NAMESPACE prometheus-grafana -o jsonpath='{.data.admin-password}' 2>/dev/null | base64 -d || echo "")
if [ -n "$GRAFANA_PASS" ]; then
    run_cmd "Grafana Health" "curl -u admin:$GRAFANA_PASS --max-time 10 http://localhost:3000/api/health 2>&1" "" 15
    run_cmd "Grafana Data Sources" "curl -u admin:$GRAFANA_PASS --max-time 10 http://localhost:3000/api/datasources 2>&1" "" 15
    run_cmd "Grafana Dashboards" "curl -u admin:$GRAFANA_PASS --max-time 10 http://localhost:3000/api/search 2>&1" "" 15
fi

# Jenkins
echo -e "${YELLOW}Checking Jenkins pod readiness (may take longer)...${NC}"
JENKINS_EXISTS=$(timeout 10 kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=jenkins --no-headers 2>/dev/null | wc -l || echo "0")
if [ "$JENKINS_EXISTS" -eq 0 ]; then
    echo -e "${YELLOW}⚠️  Jenkins not installed - skipping readiness check${NC}" | tee -a "$LOG_FILE"
else
    if check_pod_ready "$NAMESPACE" "app.kubernetes.io/name=jenkins" 120 1; then
        echo -e "${GREEN}✓ Jenkins pod is ready${NC}" | tee -a "$LOG_FILE"
    else
        echo -e "${YELLOW}⚠️  Jenkins pod not ready (may still be starting)${NC}" | tee -a "$LOG_FILE"
        FAILED_CHECKS+=("Jenkins pod not ready")
    fi
fi

validate_count "pods" "$NAMESPACE" "app.kubernetes.io/name=jenkins" 1 3

run_cmd "Jenkins Pods" "kubectl get pods -n $NAMESPACE -l app.kubernetes.io/name=jenkins -o yaml" "" 30
run_cmd "Jenkins Services" "kubectl get svc -n $NAMESPACE | grep jenkins" "" 30
run_cmd "Jenkins Admin Password" "kubectl exec -n $NAMESPACE jenkins-0 -- cat /run/secrets/additional/chart-admin-password 2>&1" "" 30

# Start Jenkins port-forward
kubectl port-forward -n $NAMESPACE svc/jenkins 8081:8080 >> "$LOG_FILE" 2>&1 &
JENKINS_PF_PID=$!
PORT_FORWARD_PIDS+=($JENKINS_PF_PID)
sleep 5

if ! ps -p $JENKINS_PF_PID > /dev/null 2>&1; then
    echo -e "${RED}✗ FAILED: Jenkins port-forward did not start${NC}" | tee -a "$LOG_FILE"
    FAILED_CHECKS+=("Jenkins port-forward failed")
else
    if ps -ef | grep '[k]ubectl port-forward' | grep -q '8081:8080'; then
        echo -e "${GREEN}✓ Jenkins port-forward running (PID: $JENKINS_PF_PID, port 8081:8080 active)${NC}" | tee -a "$LOG_FILE"
    else
        echo -e "${YELLOW}⚠️  Jenkins port-forward PID exists but port 8081:8080 may not be active${NC}" | tee -a "$LOG_FILE"
        FAILED_CHECKS+=("Jenkins port-forward port not active")
    fi
fi

JENKINS_PASSWORD=$(timeout 10 kubectl exec -n $NAMESPACE jenkins-0 -- cat /run/secrets/additional/chart-admin-password 2>/dev/null || echo "")
if [ -n "$JENKINS_PASSWORD" ]; then
    run_cmd "Jenkins API Info" "curl -u admin:$JENKINS_PASSWORD --max-time 10 http://localhost:8081/api/json 2>&1" "" 15
    run_cmd "Jenkins Plugins" "curl -u admin:$JENKINS_PASSWORD --max-time 10 http://localhost:8081/pluginManager/api/json?depth=1 2>&1" "" 15
    run_cmd "Jenkins Jobs" "curl -u admin:$JENKINS_PASSWORD --max-time 10 http://localhost:8081/api/json?tree=jobs[name,url,color] 2>&1" "" 15
fi

# NGINX Ingress
echo -e "${YELLOW}Checking NGINX Ingress pod readiness...${NC}"
INGRESS_EXISTS=$(timeout 10 kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/component=controller --no-headers 2>/dev/null | wc -l || echo "0")
if [ "$INGRESS_EXISTS" -eq 0 ]; then
    echo -e "${YELLOW}⚠️  NGINX Ingress not installed - skipping readiness check${NC}" | tee -a "$LOG_FILE"
else
    if check_pod_ready "$NAMESPACE" "app.kubernetes.io/component=controller" 60 1; then
        echo -e "${GREEN}✓ NGINX Ingress pods are ready${NC}" | tee -a "$LOG_FILE"
    else
        echo -e "${YELLOW}⚠️  NGINX Ingress pods not ready (may still be starting)${NC}" | tee -a "$LOG_FILE"
        FAILED_CHECKS+=("NGINX Ingress pods not ready")
    fi
fi

validate_count "pods" "$NAMESPACE" "app.kubernetes.io/component=controller" 1 5

run_cmd "NGINX Ingress Pods" "kubectl get pods -n $NAMESPACE -l app.kubernetes.io/component=controller -o yaml" "" 30
run_cmd "NGINX Ingress Services" "kubectl get svc -n $NAMESPACE -l app.kubernetes.io/component=controller -o yaml" "" 30
INGRESS_LB=$(timeout 10 kubectl get svc -n $NAMESPACE -l app.kubernetes.io/component=controller -o jsonpath='{.items[0].status.loadBalancer.ingress[0].hostname}' 2>/dev/null || echo "")
if [ -n "$INGRESS_LB" ]; then
    run_cmd "Ingress LB Connectivity" "curl -I --max-time 10 http://$INGRESS_LB 2>&1" "" 15
    run_cmd "Ingress LB HTTPS Connectivity" "curl -Ik --max-time 10 https://$INGRESS_LB 2>&1" "" 15
fi
run_cmd "Ingress Class" "kubectl get ingressclass -o yaml" "" 30
run_cmd "Ingress Routes" "kubectl get ingress -A -o yaml" "" 30

# Namespace Isolation
run_cmd "Network Policies" "kubectl get netpol -A -o yaml" "" 30
run_cmd "Network Policy Details" "kubectl describe netpol -A" "" 60
run_cmd "Namespace Details" "kubectl get ns $NAMESPACE -o yaml" "" 30

# Resource Quotas
run_cmd "Resource Quotas" "kubectl get quota -n $NAMESPACE -o yaml" "" 30
run_cmd "Resource Quota Details" "kubectl describe quota -n $NAMESPACE" "" 30

# Test quota enforcement
cat <<EOF | timeout 30 kubectl apply -f - >> "$LOG_FILE" 2>&1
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

sleep 3
run_cmd "Quota Test Pod" "kubectl get pod quota-test-$$ -n $NAMESPACE -o yaml" "" 30
run_cmd "Quota Test Pod Events" "kubectl describe pod quota-test-$$ -n $NAMESPACE" "" 30
timeout 10 kubectl delete pod quota-test-$$ -n $NAMESPACE --ignore-not-found=true >> "$LOG_FILE" 2>&1 || true

# IAM Roles for Service Accounts
run_cmd "Service Accounts with IAM" "kubectl get sa -n $NAMESPACE -o json | jq -r '.items[] | select(.metadata.annotations.\"eks.amazonaws.com/role-arn\") | {name: .metadata.name, role: .metadata.annotations.\"eks.amazonaws.com/role-arn\"}'" "" 30
run_cmd "ArgoCD Service Account" "kubectl get sa argocd-server -n $NAMESPACE -o yaml" "" 30
run_cmd "Vault Service Account" "kubectl get sa vault -n $NAMESPACE -o yaml" "" 30

# Check IAM roles
for role_arn in $(timeout 10 kubectl get sa -A -o json 2>/dev/null | jq -r '.items[] | select(.metadata.annotations."eks.amazonaws.com/role-arn") | .metadata.annotations."eks.amazonaws.com/role-arn"' 2>/dev/null || echo ""); do
    role_name=$(echo "$role_arn" | cut -d'/' -f2)
    run_cmd "IAM Role Policies: $role_name" "aws iam list-attached-role-policies --role-name $role_name --output json 2>&1" "" 30
    run_cmd "IAM Role Inline Policies: $role_name" "aws iam list-role-policies --role-name $role_name --output json 2>&1" "" 30
done

# ==========================================
# CI/CD PIPELINE
# ==========================================
echo "Checking CI/CD pipeline..."

if [ -n "$JENKINS_PASSWORD" ]; then
    run_cmd "Jenkins Pipeline Jobs" "curl -u admin:$JENKINS_PASSWORD --max-time 10 http://localhost:8081/api/json?tree=jobs[name,url,lastBuild[number,result,timestamp]] 2>&1" "" 15
fi

run_cmd "ECR Repositories" "aws ecr describe-repositories --output json" "" 30
run_cmd "ECR Images" "aws ecr describe-repositories --query 'repositories[*].repositoryName' --output text | xargs -I {} timeout 30 aws ecr list-images --repository-name {} --output json 2>&1" "" 60

# ==========================================
# COST MONITORING
# ==========================================
echo "Checking cost monitoring..."

run_cmd "CloudWatch Billing Alarms" "aws cloudwatch describe-alarms --alarm-name-prefix 'billing' --output json" "" 30
run_cmd "SNS Topics" "aws sns list-topics --output json" "" 30
run_cmd "SNS Subscriptions" "aws sns list-subscriptions --output json" "" 30
run_cmd "CloudWatch Metrics Namespaces" "aws cloudwatch list-metrics --namespace AWS/Billing --output json 2>&1" "" 30

# ==========================================
# SECURITY BASELINE
# ==========================================
echo "Checking security baseline..."

run_cmd "Vault Kubernetes Auth" "kubectl exec -n $NAMESPACE vault-0 -- vault auth list 2>&1 | grep -A 10 kubernetes" "" 30
run_cmd "ArgoCD RBAC Config" "kubectl get configmap argocd-rbac-cm -n $NAMESPACE -o yaml 2>&1" "" 30
run_cmd "All Network Policies" "kubectl get netpol -A -o json" "" 30
run_cmd "Secrets in base-services" "kubectl get secrets -n $NAMESPACE -o yaml" "" 30
run_cmd "RBAC Roles" "kubectl get roles -n $NAMESPACE -o yaml" "" 30
run_cmd "RBAC RoleBindings" "kubectl get rolebindings -n $NAMESPACE -o yaml" "" 30
run_cmd "ClusterRoles" "kubectl get clusterroles | grep -E 'argocd|vault|jenkins'" "" 30
run_cmd "ClusterRoleBindings" "kubectl get clusterrolebindings | grep -E 'argocd|vault|jenkins'" "" 30

# PodSecurityPolicies / OPA Gatekeeper / Kyverno
echo -e "${YELLOW}Checking for Pod Security Policies / OPA Gatekeeper / Kyverno...${NC}"

# PodSecurityPolicies (deprecated but may still be in use)
PSP_COUNT=$(timeout 10 kubectl get psp --no-headers 2>/dev/null | wc -l || echo "0")
if [ "$PSP_COUNT" -gt 0 ]; then
    echo -e "${GREEN}✓ PodSecurityPolicies found ($PSP_COUNT)${NC}" | tee -a "$LOG_FILE"
    run_cmd "PodSecurityPolicies" "kubectl get psp -o yaml" "" 30
else
    echo -e "${YELLOW}⚠️  PodSecurityPolicies not found (may be using Pod Security Standards)${NC}" | tee -a "$LOG_FILE"
fi

# OPA Gatekeeper
GATEKEEPER_PODS=$(timeout 10 kubectl get pods -A -l control-plane=controller-manager --no-headers 2>/dev/null | wc -l || echo "0")
if [ "$GATEKEEPER_PODS" -gt 0 ]; then
    echo -e "${GREEN}✓ OPA Gatekeeper found ($GATEKEEPER_PODS pod(s))${NC}" | tee -a "$LOG_FILE"
    run_cmd "OPA Gatekeeper Pods" "kubectl get pods -A -l control-plane=controller-manager -o wide" "" 30
    run_cmd "OPA Gatekeeper Constraints" "kubectl get constraints -A -o yaml 2>&1 || echo 'No constraints found'" "" 30
    run_cmd "OPA Gatekeeper ConstraintTemplates" "kubectl get constrainttemplates -o yaml 2>&1 || echo 'No constraint templates found'" "" 30
else
    echo -e "${YELLOW}⚠️  OPA Gatekeeper not found${NC}" | tee -a "$LOG_FILE"
fi

# Kyverno
KYVERNO_PODS=$(timeout 10 kubectl get pods -A -l app.kubernetes.io/name=kyverno --no-headers 2>/dev/null | wc -l || echo "0")
if [ "$KYVERNO_PODS" -gt 0 ]; then
    echo -e "${GREEN}✓ Kyverno found ($KYVERNO_PODS pod(s))${NC}" | tee -a "$LOG_FILE"
    run_cmd "Kyverno Pods" "kubectl get pods -A -l app.kubernetes.io/name=kyverno -o wide" "" 30
    run_cmd "Kyverno Policies" "kubectl get policies -A -o yaml 2>&1 || echo 'No policies found'" "" 30
    run_cmd "Kyverno ClusterPolicies" "kubectl get clusterpolicies -o yaml 2>&1 || echo 'No cluster policies found'" "" 30
else
    echo -e "${YELLOW}⚠️  Kyverno not found${NC}" | tee -a "$LOG_FILE"
fi

# Pod Security Standards (PSA)
run_cmd "Pod Security Standards (Namespace Labels)" "kubectl get ns -o json | jq -r '.items[] | select(.metadata.labels.\"pod-security.kubernetes.io/enforce\" or .metadata.labels.\"pod-security.kubernetes.io/audit\" or .metadata.labels.\"pod-security.kubernetes.io/warn\") | {name: .metadata.name, enforce: .metadata.labels.\"pod-security.kubernetes.io/enforce\", audit: .metadata.labels.\"pod-security.kubernetes.io/audit\", warn: .metadata.labels.\"pod-security.kubernetes.io/warn\"}'" "" 30

# ==========================================
# OBSERVABILITY
# ==========================================
echo "Checking observability..."

if [ -n "$GRAFANA_PASS" ]; then
    run_cmd "Prometheus Targets Status" "curl -s --max-time 10 http://localhost:9090/api/v1/targets 2>&1 | jq '.data.activeTargets[] | {job: .labels.job, health: .health, lastError: .lastError}'" "" 15
    run_cmd "Grafana Dashboard List" "curl -u admin:$GRAFANA_PASS --max-time 10 http://localhost:3000/api/search 2>&1" "" 15
fi

run_cmd "CloudWatch Log Groups" "aws logs describe-log-groups --log-group-name-prefix /aws/eks --output json" "" 30
run_cmd "CloudWatch Log Streams" "aws logs describe-log-streams --log-group-name /aws/eks/$CLUSTER_NAME/cluster --max-items 10 --output json 2>&1" "" 30
run_cmd "Prometheus Alert Rules" "kubectl get prometheusrules -n $NAMESPACE -o yaml" "" 30
run_cmd "Alertmanager Config" "kubectl get configmap -n $NAMESPACE | grep alertmanager" "" 30
run_cmd "Prometheus Config" "kubectl get configmap -n $NAMESPACE | grep prometheus" "" 30

# ==========================================
# TERRAFORM STATE
# ==========================================
echo "Checking Terraform state..."

if [ -d "$TERRAFORM_DIR" ]; then
    cd "$TERRAFORM_DIR" || true
    run_cmd "Terraform State List" "terraform state list 2>&1" "" 60
    run_cmd "Terraform Outputs" "terraform output -json 2>&1" "" 30
    run_cmd "Terraform Plan (dry-run)" "terraform plan -out=/dev/null 2>&1" "" 120
    cd - > /dev/null || true
fi

# ==========================================
# GIT STATUS
# ==========================================
echo "Checking version control..."

run_cmd "Git Status" "git status"
run_cmd "Git Tracked Files" "git ls-files | grep -E '\.(tf|yaml|yml|sh)$'"
run_cmd "Git Uncommitted Changes" "git diff --stat"
run_cmd "Git Recent Commits" "git log --oneline -10"

# ==========================================
# SERVICE URLs AND CREDENTIALS
# ==========================================
echo "Collecting service URLs and credentials..."

echo "" >> "$LOG_FILE"
echo "========================================" >> "$LOG_FILE"
echo "SERVICE URLs AND CREDENTIALS" >> "$LOG_FILE"
echo "========================================" >> "$LOG_FILE"
echo "" >> "$LOG_FILE"

echo "=== CLUSTER ACCESS ===" >> "$LOG_FILE"
if [ -n "$CLUSTER_NAME" ]; then
    REGION=$(timeout 10 aws eks describe-cluster --name $CLUSTER_NAME --query 'cluster.arn' --output text 2>/dev/null | cut -d: -f4 || echo "us-east-1")
    echo "Cluster: $CLUSTER_NAME" >> "$LOG_FILE"
    echo "Region: $REGION" >> "$LOG_FILE"
    echo "Command: aws eks update-kubeconfig --region $REGION --name $CLUSTER_NAME" >> "$LOG_FILE"
fi
echo "" >> "$LOG_FILE"

echo "=== ARGOCD ===" >> "$LOG_FILE"
ARGOCD_URL=$(timeout 10 kubectl get svc argocd-server -n $NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || echo "localhost:8080 (port-forward)")
ARGOCD_PASS=$(timeout 10 kubectl -n $NAMESPACE get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' 2>/dev/null | base64 -d || echo "N/A")
echo "URL: https://$ARGOCD_URL" >> "$LOG_FILE"
echo "Username: admin" >> "$LOG_FILE"
echo "Password: $ARGOCD_PASS" >> "$LOG_FILE"
echo "" >> "$LOG_FILE"

echo "=== GRAFANA ===" >> "$LOG_FILE"
GRAFANA_URL=$(timeout 10 kubectl get svc prometheus-grafana -n $NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || echo "localhost:3000 (port-forward)")
echo "URL: http://$GRAFANA_URL" >> "$LOG_FILE"
echo "Username: admin" >> "$LOG_FILE"
echo "Password: $GRAFANA_PASS" >> "$LOG_FILE"
echo "" >> "$LOG_FILE"

echo "=== JENKINS ===" >> "$LOG_FILE"
JENKINS_URL=$(timeout 10 kubectl get svc jenkins -n $NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || echo "localhost:8081 (port-forward)")
echo "URL: http://$JENKINS_URL" >> "$LOG_FILE"
echo "Username: admin" >> "$LOG_FILE"
echo "Password: $JENKINS_PASSWORD" >> "$LOG_FILE"
echo "" >> "$LOG_FILE"

echo "=== TERRAFORM STATE ===" >> "$LOG_FILE"
echo "S3 Bucket: devops-tfstate" >> "$LOG_FILE"
echo "DynamoDB Table: devops-tfstate-lock" >> "$LOG_FILE"
echo "State Key: sandbox/terraform.tfstate" >> "$LOG_FILE"
echo "" >> "$LOG_FILE"

# Final summary
echo "" >> "$LOG_FILE"
echo "========================================" >> "$LOG_FILE"
echo "Diagnostic Complete" >> "$LOG_FILE"
echo "Ended: $(date)" >> "$LOG_FILE"
echo "Log file: $LOG_FILE" >> "$LOG_FILE"
echo "========================================" >> "$LOG_FILE"

# Print failure summary
echo ""
echo "========================================" | tee -a "$LOG_FILE"
echo "DIAGNOSTIC SUMMARY" | tee -a "$LOG_FILE"
echo "========================================" | tee -a "$LOG_FILE"
echo "" | tee -a "$LOG_FILE"

if [ ${#FAILED_CHECKS[@]} -eq 0 ]; then
    echo -e "${GREEN}✓ No critical failures detected${NC}" | tee -a "$LOG_FILE"
    echo "All checks completed. Review the log file for detailed output." | tee -a "$LOG_FILE"
else
    echo -e "${RED}✗ FAILURES DETECTED: ${#FAILED_CHECKS[@]} issue(s)${NC}" | tee -a "$LOG_FILE"
    echo "" | tee -a "$LOG_FILE"
    echo "Failed checks:" | tee -a "$LOG_FILE"
    for check in "${FAILED_CHECKS[@]}"; do
        echo -e "  ${RED}✗${NC} $check" | tee -a "$LOG_FILE"
    done
    echo "" | tee -a "$LOG_FILE"
    echo "Review the log file for detailed error information." | tee -a "$LOG_FILE"
fi

echo "" | tee -a "$LOG_FILE"
echo "All output saved to: $LOG_FILE" | tee -a "$LOG_FILE"
echo "Review the log file to diagnose each component." | tee -a "$LOG_FILE"

