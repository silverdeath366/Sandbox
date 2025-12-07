#!/bin/bash
# Script to get service URLs and access information

set -e

NAMESPACE="base-services"

echo "🔍 Getting service information for namespace: $NAMESPACE"
echo ""

# Get cluster name
CLUSTER_NAME=$(kubectl config view --minify -o jsonpath='{.clusters[0].name}' | sed 's/-cluster$//')

# Get Ingress LoadBalancer URL
echo "📡 NGINX Ingress LoadBalancer:"
INGRESS_LB=$(kubectl get svc nginx-ingress-controller -n $NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || echo "Not ready yet")
if [ -z "$INGRESS_LB" ] || [ "$INGRESS_LB" = "Not ready yet" ]; then
    echo "   ⚠️  LoadBalancer is not ready yet. Waiting..."
    kubectl wait --for=condition=ready pod -l app.kubernetes.io/component=controller -n $NAMESPACE --timeout=300s
    INGRESS_LB=$(kubectl get svc nginx-ingress-controller -n $NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
fi
echo "   URL: http://$INGRESS_LB"
echo ""

# ArgoCD
echo "🚀 ArgoCD:"
ARGOCD_POD=$(kubectl get pods -n $NAMESPACE -l app.kubernetes.io/name=argocd-server -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
if [ -n "$ARGOCD_POD" ]; then
    ARGOCD_PASSWORD=$(kubectl -n $NAMESPACE get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" 2>/dev/null | base64 -d)
    if [ -n "$ARGOCD_PASSWORD" ]; then
        echo "   Username: admin"
        echo "   Password: $ARGOCD_PASSWORD"
        echo "   Port-forward: kubectl port-forward svc/argocd-server -n $NAMESPACE 8080:443"
        echo "   Access: https://localhost:8080"
    else
        echo "   ⚠️  ArgoCD is not ready yet"
    fi
else
    echo "   ⚠️  ArgoCD is not deployed yet"
fi
echo ""

# Grafana
echo "📊 Grafana:"
GRAFANA_POD=$(kubectl get pods -n $NAMESPACE -l app.kubernetes.io/name=grafana -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
if [ -n "$GRAFANA_POD" ]; then
    GRAFANA_PASSWORD=$(kubectl get secret -n $NAMESPACE prometheus-grafana -o jsonpath="{.data.admin-password}" 2>/dev/null | base64 -d)
    if [ -n "$GRAFANA_PASSWORD" ]; then
        echo "   Username: admin"
        echo "   Password: $GRAFANA_PASSWORD"
        echo "   Port-forward: kubectl port-forward svc/prometheus-grafana -n $NAMESPACE 3000:80"
        echo "   Access: http://localhost:3000"
    else
        echo "   ⚠️  Grafana is not ready yet"
    fi
else
    echo "   ⚠️  Grafana is not deployed yet"
fi
echo ""

# Jenkins
echo "🔧 Jenkins:"
JENKINS_POD=$(kubectl get pods -n $NAMESPACE -l app.kubernetes.io/name=jenkins -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
if [ -n "$JENKINS_POD" ]; then
    JENKINS_PASSWORD=$(kubectl exec -n $NAMESPACE $JENKINS_POD -- cat /run/secrets/additional/chart-admin-password 2>/dev/null || echo "")
    if [ -n "$JENKINS_PASSWORD" ]; then
        echo "   Username: admin"
        echo "   Password: $JENKINS_PASSWORD"
        echo "   Port-forward: kubectl port-forward svc/jenkins -n $NAMESPACE 8080:8080"
        echo "   Access: http://localhost:8080"
    else
        echo "   ⚠️  Jenkins is not ready yet"
    fi
else
    echo "   ⚠️  Jenkins is not deployed yet"
fi
echo ""

# Karpenter
echo "⚡ Karpenter:"
KARPENTER_STATUS=$(kubectl get pods -n $NAMESPACE -l app.kubernetes.io/name=karpenter -o jsonpath='{.items[0].status.phase}' 2>/dev/null || echo "Not found")
if [ "$KARPENTER_STATUS" != "Not found" ]; then
    echo "   Status: $KARPENTER_STATUS"
    echo "   Logs: kubectl logs -n $NAMESPACE -l app.kubernetes.io/name=karpenter -f"
else
    echo "   ⚠️  Karpenter is not deployed yet"
fi
echo ""

# Cluster Info
echo "☸️  EKS Cluster:"
echo "   Cluster: $CLUSTER_NAME"
echo "   Configure kubectl: aws eks update-kubeconfig --region us-east-1 --name $CLUSTER_NAME-cluster"
echo ""

echo "✅ Service information retrieved!"

