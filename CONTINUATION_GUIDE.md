# Continuation Guide - Next Session

## 📋 Current Project Status

### ✅ What's Completed

1. **Infrastructure Deployed:**
   - ✅ EKS Cluster: `sandbox-production-cluster` (us-east-1)
   - ✅ VPC with public/private subnets (multi-AZ)
   - ✅ EBS CSI Driver (working)
   - ✅ NGINX Ingress Controller (deployed & tested)
   - ✅ Vault (deployed, using S3 backend + KMS auto-unseal)
   - ✅ 2 static nodes (t3.medium)

2. **Vault Configuration:**
   - ✅ Using S3 backend (not PVC)
   - ✅ KMS auto-unseal configured and tested
   - ✅ Secret injection tested and working
   - ✅ Kubernetes auth enabled
   - ✅ UI accessible (port-forward: `kubectl port-forward -n base-services svc/vault 8200:8200`)

3. **LoadBalancer:**
   - ✅ NGINX Ingress LoadBalancer tested and working
   - ✅ External URL: `a3150286ed01b4898bce98d832f006c2-1ca0fc33a7c6686b.elb.us-east-1.amazonaws.com`
   - ✅ Service: `nginx-ingress-ingress-nginx-controller` (type: LoadBalancer)

4. **Karpenter:**
   - ✅ Infrastructure configured in Terraform (IAM roles, SQS, SNS)
   - ❌ Controller NOT deployed yet
   - ❌ Manifests need cluster name fix
   - ❌ NodePool/EC2NodeClass not applied

---

## 🎯 Next Steps (In Order)

### Step 1: Enable Karpenter (Automatic Scaling)

**Why:** Enable automatic node scaling for future services (ArgoCD, Jenkins, etc.)

**Tasks:**
1. Fix Karpenter manifests (update cluster name)
   - File: `kubernetes-manifests/karpenter/ec2nodeclass.yaml`
   - Change: `devops-sandbox-cluster` → `sandbox-production-cluster` (3 places)
   
2. Deploy Karpenter controller
   - Get values from Terraform outputs
   - Install via Helm (OCI chart)

3. Apply NodePool and EC2NodeClass
   - `kubectl apply -f kubernetes-manifests/karpenter/`

4. Verify Karpenter is working

**Benefits:**
- Automatic scaling when deploying services
- Automatic scale-down when idle (saves money)
- Uses Spot instances (60-90% cheaper)

---

### Step 2: Reduce Static Nodes (Cost Optimization)

**Current:** 2 nodes × t3.medium

**Change to:** 1 node (minimum for core services)

**Why:** Karpenter will handle scaling automatically

**Option:**
- Manual: `aws eks update-nodegroup-config --scaling-config desiredSize=1`
- Or: Update Terraform `node_desired_size = 1`

---

### Step 3: Deploy ArgoCD

**Status:** Commented out in Terraform (waiting for resources)

**Tasks:**
1. Uncomment ArgoCD Helm release in `terraform/modules/base-services/main.tf`
2. Run `terraform apply`
3. Karpenter will auto-scale nodes if needed
4. Access via LoadBalancer (ingress configured)

---

### Step 4: Deploy Jenkins

**Status:** Commented out in Terraform

**Tasks:**
1. Uncomment Jenkins Helm release
2. Run `terraform apply`
3. Access via LoadBalancer

---

### Step 5: Deploy Prometheus/Grafana (Optional)

**Status:** Commented out in Terraform

**Tasks:**
1. Uncomment Prometheus Helm release
2. Run `terraform apply`
3. Access Grafana via LoadBalancer

---

## 📝 Key Information

### Cluster Details
- **Cluster Name:** `sandbox-production-cluster`
- **Region:** `us-east-1`
- **Project Name:** `sandbox-production`
- **Namespace:** `base-services`
- **Static Nodes:** 2 × t3.medium (should reduce to 1)

### Important Resources

**LoadBalancer:**
- Service: `nginx-ingress-ingress-nginx-controller`
- External URL: `a3150286ed01b4898bce98d832f006c2-1ca0fc33a7c6686b.elb.us-east-1.amazonaws.com`
- Type: AWS NLB (Network Load Balancer)

**Vault:**
- Storage: S3 backend
- Unseal: KMS auto-unseal (tested and working)
- UI: Port-forward to `localhost:8200`
- Namespace: `base-services`

**Terraform State:**
- Backend: S3 (`devops-tfstate` bucket)
- Region: `us-east-1`

---

## 🔧 Important Files & Locations

### Terraform
- **Main config:** `terraform/environments/sandbox/main.tf`
- **Terraform vars:** `terraform/environments/sandbox/terraform.tfvars`
- **Modules:**
  - `terraform/modules/vpc/` - VPC configuration
  - `terraform/modules/eks/` - EKS cluster
  - `terraform/modules/base-services/` - Services (Vault, NGINX, etc.)
  - `terraform/modules/vault-storage/` - S3 + KMS for Vault

### Kubernetes Manifests
- **Karpenter:** `kubernetes-manifests/karpenter/`
  - `ec2nodeclass.yaml` - Needs cluster name fix
  - `nodepool.yaml` - Already configured

### Helm Values
- **Location:** `terraform/modules/base-services/helm-values/`
- **Files:**
  - `vault-values-s3.yaml.tpl` - Vault S3/KMS config
  - `nginx-ingress-values.yaml` - NGINX config
  - `argocd-values.yaml` - ArgoCD config (ready)
  - `jenkins-values.yaml` - Jenkins config (ready)
  - `prometheus-values.yaml` - Prometheus config (ready)

---

## 🚀 Quick Commands Reference

### Check Status
```bash
# Cluster status
kubectl get nodes
kubectl get pods -n base-services

# LoadBalancer
kubectl get svc -n base-services | grep LoadBalancer

# Vault
kubectl get pods -n base-services | grep vault
kubectl port-forward -n base-services svc/vault 8200:8200
```

### Terraform
```bash
cd terraform/environments/sandbox
terraform plan
terraform apply
terraform output  # See all outputs
```

### Karpenter Setup
```bash
# Get Terraform outputs
CLUSTER_NAME=$(terraform output -raw cluster_name)
KARPENTER_ROLE_ARN=$(terraform output -raw karpenter_controller_role_arn)
INSTANCE_PROFILE="sandbox-production-karpenter-node-instance-profile"
QUEUE_NAME="sandbox-production-karpenter-interruptions"

# Install Karpenter
helm install karpenter oci://public.ecr.aws/karpenter/karpenter \
  --version v0.37.0 \
  --namespace karpenter \
  --create-namespace \
  --set serviceAccount.annotations."eks\.amazonaws\.com/role-arn"=$KARPENTER_ROLE_ARN \
  --set settings.clusterName=$CLUSTER_NAME \
  --set settings.defaultInstanceProfile=$INSTANCE_PROFILE \
  --set settings.interruptionQueue=$QUEUE_NAME
```

---

## ⚠️ Important Notes

### Resource Constraints
- **Current:** 2 nodes × t3.medium = ~4 CPUs, ~8GB RAM
- **Need for all services:** More resources required
- **Solution:** Enable Karpenter first, then deploy services (auto-scales)

### Cost Optimization
- **Current cost:** ~$60-80/month (2 nodes 24/7)
- **With Karpenter:** ~$1-3/day (only when using) + Spot instances (60-90% cheaper)
- **Reduce static nodes:** To 1 node (saves ~$30-40/month)

### Vault Credentials
- **Root token:** Stored in Vault UI (logged in)
- **KMS keys:** Managed by AWS (auto-unseal working)
- **No manual unsealing needed**

---

## 📋 Priority Checklist

### Immediate (Before Deploying More Services)
- [ ] Fix Karpenter manifests (cluster name)
- [ ] Deploy Karpenter controller
- [ ] Apply NodePool and EC2NodeClass
- [ ] Verify Karpenter is working
- [ ] (Optional) Reduce static nodes to 1

### Next (Deploy Services)
- [ ] Uncomment ArgoCD in Terraform
- [ ] Deploy ArgoCD
- [ ] Uncomment Jenkins in Terraform
- [ ] Deploy Jenkins
- [ ] (Optional) Deploy Prometheus/Grafana

---

## 🎯 Strategy Summary

**Current State:**
- ✅ Core infrastructure ready
- ✅ Vault working (S3 + KMS)
- ✅ LoadBalancer tested
- ❌ Karpenter not enabled yet

**Next Actions:**
1. Enable Karpenter (automatic scaling)
2. Deploy ArgoCD
3. Deploy Jenkins
4. Add more services as needed

**Benefits:**
- Automatic scaling (no manual intervention)
- Cost savings (Spot instances + auto-scale down)
- Easy to add more services (Karpenter handles scaling)

---

## 📚 Useful Documentation

- **Vault S3/KMS:** `README_VAULT_S3_KMS.md` (if exists)
- **Setup script:** `setup.sh`
- **Destroy script:** `destroy.sh`

---

## 💡 Key Decisions Made

1. **Vault Storage:** S3 backend (not PVC) - more resilient
2. **Vault Unseal:** KMS auto-unseal - no manual keys needed
3. **Scaling:** Use Karpenter (not Cluster Autoscaler) - better cost optimization
4. **LoadBalancer:** AWS NLB (Network Load Balancer) - already configured
5. **Node Strategy:** 1 static node + Karpenter spot nodes

---

## 🚨 Known Issues / Notes

1. **Karpenter manifests:** Cluster name needs update (3 places in `ec2nodeclass.yaml`)
2. **Resource quota:** May need to increase if deploying all services at once
3. **Static nodes:** Should reduce to 1 after Karpenter is enabled

---

**Ready to continue! Start with enabling Karpenter, then deploy services.**

