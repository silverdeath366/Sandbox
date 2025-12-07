# Quick Start - Next Session

## 🎯 Current Status

✅ **Working:**
- EKS Cluster (`sandbox-production-cluster`)
- Vault (S3 + KMS auto-unseal)
- NGINX Ingress LoadBalancer (tested)
- 2 static nodes

❌ **Not Done:**
- Karpenter (infrastructure ready, controller not deployed)
- ArgoCD (commented out in Terraform)
- Jenkins (commented out in Terraform)

---

## 🚀 Next Steps (Priority Order)

### 1. Enable Karpenter (30 min)

**Fix manifests:**
```bash
# Update cluster name in:
kubernetes-manifests/karpenter/ec2nodeclass.yaml
# Change: devops-sandbox-cluster → sandbox-production-cluster (3 places)
```

**Deploy:**
```bash
cd terraform/environments/sandbox
CLUSTER_NAME=$(terraform output -raw cluster_name)
KARPENTER_ROLE_ARN=$(terraform output -raw karpenter_controller_role_arn)

helm install karpenter oci://public.ecr.aws/karpenter/karpenter \
  --version v0.37.0 \
  --namespace karpenter \
  --create-namespace \
  --set serviceAccount.annotations."eks\.amazonaws\.com/role-arn"=$KARPENTER_ROLE_ARN \
  --set settings.clusterName=$CLUSTER_NAME \
  --set settings.defaultInstanceProfile=sandbox-production-karpenter-node-instance-profile \
  --set settings.interruptionQueue=sandbox-production-karpenter-interruptions

kubectl apply -f kubernetes-manifests/karpenter/
```

### 2. Reduce Static Nodes (Optional)

```bash
aws eks update-nodegroup-config \
  --cluster-name sandbox-production-cluster \
  --nodegroup-name sandbox-production-node-group \
  --scaling-config desiredSize=1,minSize=1,maxSize=2
```

### 3. Deploy ArgoCD

Uncomment in `terraform/modules/base-services/main.tf`:
- Find `# resource "helm_release" "argocd"`
- Uncomment the block
- Run `terraform apply`

### 4. Deploy Jenkins

Same as ArgoCD - uncomment and apply.

---

## 📋 Key Info

- **Cluster:** `sandbox-production-cluster` (us-east-1)
- **LoadBalancer:** `a3150286ed01b4898bce98d832f006c2-1ca0fc33a7c6686b.elb.us-east-1.amazonaws.com`
- **Vault UI:** `kubectl port-forward -n base-services svc/vault 8200:8200`

---

## 📖 Full Guide

See `CONTINUATION_GUIDE.md` for complete details.

---

**Start with: Enable Karpenter → Then deploy services!**

