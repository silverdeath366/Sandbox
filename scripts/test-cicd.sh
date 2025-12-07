#!/bin/bash
# CI/CD Pipeline Test Script
# This script helps verify the CI/CD pipeline is working

set -e

echo "🔄 CI/CD PIPELINE TEST"
echo "======================"
echo ""

# Colors
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

PASSED=0
FAILED=0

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

echo "1. Checking GitLab repository connection..."
if git remote -v | grep -q "gitlab"; then
    check "GitLab remote configured"
    GIT_URL=$(git remote get-url origin)
    echo "   Repository: $GIT_URL"
else
    echo -e "${YELLOW}⚠️  WARNING${NC}: GitLab remote not found"
    echo "   Please configure: git remote add origin <gitlab-url>"
fi
echo ""

echo "2. Checking Jenkins connectivity..."
JENKINS_POD=$(kubectl get pods -n base-services -l app.kubernetes.io/name=jenkins -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
if [ -n "$JENKINS_POD" ]; then
    JENKINS_STATUS=$(kubectl get pod "$JENKINS_POD" -n base-services -o jsonpath='{.status.phase}')
    if [ "$JENKINS_STATUS" = "Running" ]; then
        check "Jenkins is running"
        
        # Check if Jenkins is accessible via port-forward
        echo "   To access Jenkins, run:"
        echo "   kubectl port-forward svc/jenkins -n base-services 8080:8080"
        echo "   Then visit: http://localhost:8080"
    else
        check "Jenkins is running"
    fi
else
    check "Jenkins is running"
fi
echo ""

echo "3. Checking Terraform setup for validation..."
if [ -f "terraform/environments/sandbox/main.tf" ]; then
    cd terraform/environments/sandbox
    if terraform init -backend=false &>/dev/null; then
        if terraform validate &>/dev/null; then
            check "Terraform validation works"
        else
            check "Terraform validation works"
        fi
    else
        echo -e "${YELLOW}⚠️  INFO${NC}: Terraform init needed"
    fi
    cd - &>/dev/null
else
    echo -e "${YELLOW}⚠️  WARNING${NC}: Terraform files not found"
fi
echo ""

echo "4. Checking Trivy availability..."
if docker run --rm aquasec/trivy:latest version &>/dev/null || command -v trivy &>/dev/null; then
    check "Trivy is available"
else
    echo -e "${YELLOW}ℹ️  INFO${NC}: Trivy will be available in Jenkins pipeline via Docker image"
fi
echo ""

echo "5. Checking AWS ECR access..."
if aws ecr describe-repositories --region us-east-1 &>/dev/null; then
    check "AWS ECR is accessible"
    REPO_COUNT=$(aws ecr describe-repositories --region us-east-1 --query 'length(repositories)' --output text 2>/dev/null || echo "0")
    echo "   Existing repositories: $REPO_COUNT"
else
    check "AWS ECR is accessible"
fi
echo ""

echo "6. Checking ArgoCD for GitOps deployment..."
ARGOCD_POD=$(kubectl get pods -n base-services -l app.kubernetes.io/name=argocd-server -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
if [ -n "$ARGOCD_POD" ]; then
    ARGOCD_STATUS=$(kubectl get pod "$ARGOCD_POD" -n base-services -o jsonpath='{.status.phase}')
    if [ "$ARGOCD_STATUS" = "Running" ]; then
        check "ArgoCD is running for GitOps"
        echo "   ArgoCD will automatically sync applications from Git"
    else
        check "ArgoCD is running for GitOps"
    fi
else
    check "ArgoCD is running for GitOps"
fi
echo ""

echo "7. Checking sample application structure..."
if [ -f "jenkins/Jenkinsfile" ]; then
    check "Jenkinsfile exists"
    echo "   Jenkinsfile location: jenkins/Jenkinsfile"
else
    check "Jenkinsfile exists"
fi

if [ -d "kubernetes-manifests" ]; then
    echo "   ✅ Kubernetes manifests directory exists"
else
    echo -e "${YELLOW}⚠️  WARNING${NC}: kubernetes-manifests directory not found"
fi
echo ""

echo "======================================"
echo "📋 MANUAL CI/CD TESTING STEPS"
echo "======================================"
echo ""
echo "To fully test the CI/CD pipeline, you need to:"
echo ""
echo "1. ✅ Push code to GitLab:"
echo "   git add ."
echo "   git commit -m 'Test CI/CD pipeline'"
echo "   git push origin main"
echo ""
echo "2. ✅ Configure Jenkins Webhook:"
echo "   - Go to Jenkins → Manage Jenkins → Configure System"
echo "   - Set up GitLab webhook trigger"
echo "   - Or manually trigger the job"
echo ""
echo "3. ✅ Create a Jenkins Pipeline Job:"
echo "   - New Item → Pipeline"
echo "   - Point to GitLab repository"
echo "   - Use Jenkinsfile from: jenkins/Jenkinsfile"
echo ""
echo "4. ✅ Test Pipeline Stages:"
echo "   - Terraform validate"
echo "   - Trivy security scan"
echo "   - Docker build & push to ECR"
echo "   - ArgoCD sync"
echo "   - Smoke tests"
echo ""
echo "5. ✅ Verify in ArgoCD:"
echo "   - Check if application appears"
echo "   - Verify sync status is 'Synced'"
echo ""
echo "======================================"
echo ""
echo "📊 AUTOMATED CHECKS SUMMARY"
echo "✅ Passed: $PASSED"
echo "❌ Failed: $FAILED"
echo ""

if [ $FAILED -eq 0 ]; then
    echo -e "${GREEN}🎉 All CI/CD prerequisites checked!${NC}"
else
    echo -e "${YELLOW}⚠️  Some prerequisites need attention.${NC}"
fi

