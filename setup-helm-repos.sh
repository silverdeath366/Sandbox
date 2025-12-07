#!/bin/bash
# Setup Helm Repositories for Terraform
# This script fixes Helm and adds required repositories

set -e

echo "🔧 Setting up Helm repositories for Terraform..."

# Check if Helm is available
if ! command -v helm &> /dev/null; then
    echo "❌ Helm is not installed or not in PATH"
    echo "Please install Helm first: https://helm.sh/docs/intro/install/"
    exit 1
fi

# Try to fix Helm snap if it's broken
if snap list helm &> /dev/null; then
    echo "📦 Found Helm snap installation, attempting to refresh..."
    sudo snap refresh helm || echo "⚠️  Warning: Could not refresh Helm snap. Continuing anyway..."
fi

# Add Helm repositories
echo "➕ Adding Helm repositories..."

helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx || echo "⚠️  Repository already exists or failed"
helm repo add argo https://argoproj.github.io/argo-helm || echo "⚠️  Repository already exists or failed"
helm repo add hashicorp https://helm.releases.hashicorp.com || echo "⚠️  Repository already exists or failed"
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts || echo "⚠️  Repository already exists or failed"
helm repo add jenkins https://charts.jenkins.io || echo "⚠️  Repository already exists or failed"

# Update repositories
echo "🔄 Updating Helm repository cache..."
helm repo update

# Verify repositories
echo "✅ Verifying repositories..."
helm repo list

echo ""
echo "✅ Helm repositories setup complete!"
echo "You can now run 'terraform plan' and 'terraform apply'"

