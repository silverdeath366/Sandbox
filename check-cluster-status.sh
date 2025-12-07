#!/bin/bash
# Manual Cluster Status Check
# Run this in a separate terminal to check what's happening

echo "🔍 Manual Cluster Status Check"
echo "==============================="
echo ""

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[0;34m'
NC='\033[0m'

# Step 1: Check if cluster exists
echo -e "${BLUE}1. Checking if EKS cluster exists...${NC}"
REGION="us-east-2"
CLUSTERS=$(aws eks list-clusters --region "$REGION" --output text --query 'clusters[]' 2>&1)

if [ -z "$CLUSTERS" ] || [ "$CLUSTERS" = "None" ]; then
    echo -e "${RED}❌ No clusters found in $REGION${NC}"
    echo "   Cluster may still be creating..."
else
    echo -e "${GREEN}✅ Found cluster(s): $CLUSTERS${NC}"
    CLUSTER_NAME=$(echo $CLUSTERS | awk '{print $1}')
    
    # Step 2: Check kubectl configuration
    echo ""
    echo -e "${BLUE}2. Checking kubectl configuration...${NC}"
    if kubectl cluster-info &> /dev/null; then
        echo -e "${GREEN}✅ kubectl is configured${NC}"
        kubectl cluster-info | head -1
    else
        echo -e "${YELLOW}⚠️  kubectl not configured, configuring now...${NC}"
        if [ -n "$CLUSTER_NAME" ]; then
            aws eks update-kubeconfig --region "$REGION" --name "$CLUSTER_NAME"
            if kubectl cluster-info &> /dev/null; then
                echo -e "${GREEN}✅ kubectl configured successfully${NC}"
            else
                echo -e "${RED}❌ Failed to configure kubectl${NC}"
                exit 1
            fi
        else
            echo -e "${RED}❌ Cannot configure kubectl - no cluster name${NC}"
            exit 1
        fi
    fi
    
    # Step 3: Check nodes
    echo ""
    echo -e "${BLUE}3. Checking node status...${NC}"
    echo "Running: kubectl get nodes"
    kubectl get nodes
    
    echo ""
    echo "Detailed node info:"
    kubectl get nodes -o wide
    
    # Count ready nodes
    READY_NODES=$(kubectl get nodes --no-headers 2>/dev/null | grep -c " Ready " || echo "0")
    TOTAL_NODES=$(kubectl get nodes --no-headers 2>/dev/null | wc -l || echo "0")
    
    echo ""
    if [ "$READY_NODES" -gt 0 ]; then
        echo -e "${GREEN}✅ Found $READY_NODES ready node(s) out of $TOTAL_NODES total${NC}"
    else
        echo -e "${RED}❌ No ready nodes found (Total: $TOTAL_NODES)${NC}"
        
        # Check node group status
        echo ""
        echo -e "${BLUE}4. Checking node group status in AWS...${NC}"
        NODE_GROUPS=$(aws eks list-nodegroups --cluster-name "$CLUSTER_NAME" --region "$REGION" --output text --query 'nodegroups[]' 2>&1)
        if [ -n "$NODE_GROUPS" ] && [ "$NODE_GROUPS" != "None" ]; then
            echo "Node groups: $NODE_GROUPS"
            for ng in $NODE_GROUPS; do
                echo ""
                echo "Node group: $ng"
                aws eks describe-nodegroup --cluster-name "$CLUSTER_NAME" --nodegroup-name "$ng" --region "$REGION" --query 'nodegroup.status' --output text 2>&1
            done
        else
            echo -e "${YELLOW}⚠️  No node groups found${NC}"
        fi
    fi
    
    # Step 4: Check what pods are waiting for
    echo ""
    echo -e "${BLUE}5. Checking pods in base-services namespace...${NC}"
    if kubectl get namespace base-services &> /dev/null; then
        kubectl get pods -n base-services
        echo ""
        echo "Pods waiting for nodes:"
        kubectl get pods -n base-services -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.phase}{"\t"}{.status.conditions[?(@.type=="PodScheduled")].message}{"\n"}{end}' 2>/dev/null || echo "No pods yet"
    else
        echo -e "${YELLOW}⚠️  base-services namespace doesn't exist yet${NC}"
    fi
fi

# Step 5: Check Terraform state
echo ""
echo -e "${BLUE}6. Checking Terraform state...${NC}"
echo "Run this in your terraform directory:"
echo "  cd terraform/environments/sandbox"
echo "  terraform state show module.base_services.null_resource.wait_for_nodes"
echo ""

echo "=========================================="
echo "Summary:"
echo "  - Cluster exists: $([ -n "$CLUSTERS" ] && echo "Yes" || echo "No")"
echo "  - kubectl configured: $(kubectl cluster-info &> /dev/null && echo "Yes" || echo "No")"
echo "  - Ready nodes: $READY_NODES"
echo "=========================================="

