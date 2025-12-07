#!/bin/bash
# Test Karpenter autoscaling by deploying a pod with specific requirements

set -e

echo "⚡ Testing Karpenter Autoscaling"
echo "================================"
echo ""

NAMESPACE="base-services"

# Create a test deployment that requires resources
cat <<EOF | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: karpenter-test
  namespace: default
spec:
  replicas: 1
  selector:
    matchLabels:
      app: karpenter-test
  template:
    metadata:
      labels:
        app: karpenter-test
    spec:
      containers:
      - name: stress
        image: containerstack/cpustress
        resources:
          requests:
            cpu: "1000m"
            memory: "1Gi"
          limits:
            cpu: "2000m"
            memory: "2Gi"
        command: ["/bin/sh"]
        args: ["-c", "while true; do sleep 3600; done"]
      nodeSelector:
        intent: apps
      tolerations:
      - key: spot
        value: "true"
        effect: NoSchedule
EOF

echo "✅ Test deployment created"
echo ""
echo "🔍 Monitoring node creation..."
echo ""

# Wait and watch for new nodes
for i in {1..60}; do
    NODE_COUNT=$(kubectl get nodes --no-headers | wc -l)
    PENDING_POD=$(kubectl get pods -l app=karpenter-test -o jsonpath='{.items[0].status.phase}' 2>/dev/null || echo "")
    
    echo "[$i/60] Nodes: $NODE_COUNT | Pod status: $PENDING_POD"
    
    if [ "$PENDING_POD" = "Running" ]; then
        echo ""
        echo "✅ Pod is running! Karpenter successfully provisioned a node."
        echo ""
        
        # Get the node it's running on
        NODE=$(kubectl get pod -l app=karpenter-test -o jsonpath='{.items[0].spec.nodeName}')
        echo "📍 Pod is running on node: $NODE"
        
        # Check if it's a spot instance
        INSTANCE_ID=$(kubectl get node "$NODE" -o jsonpath='{.spec.providerID}' | sed 's|.*/||')
        LIFECYCLE=$(aws ec2 describe-instances --instance-ids "$INSTANCE_ID" --query 'Reservations[0].Instances[0].InstanceLifecycle' --output text 2>/dev/null || echo "on-demand")
        
        if [ "$LIFECYCLE" = "spot" ]; then
            echo "💰 Node is a SPOT instance!"
        else
            echo "💵 Node is an on-demand instance"
        fi
        
        echo ""
        echo "🧹 Cleaning up test deployment..."
        kubectl delete deployment karpenter-test --ignore-not-found=true
        
        exit 0
    fi
    
    sleep 5
done

echo ""
echo "❌ Timeout waiting for pod to be scheduled. Check Karpenter logs:"
echo "   kubectl logs -n $NAMESPACE -l app.kubernetes.io/name=karpenter"
echo ""
kubectl delete deployment karpenter-test --ignore-not-found=true
exit 1

