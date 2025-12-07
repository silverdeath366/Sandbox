# Git Repository Setup Commands

## 🚀 Quick Setup (Run These Commands)

### Step 1: Initialize Git Repository (if not already done)
```bash
git init
```

### Step 2: Add All Files
```bash
git add .
```

### Step 3: Check What Will Be Committed
```bash
git status
```

### Step 4: Create Initial Commit
```bash
git commit -m "Initial commit: EKS infrastructure with Vault, NGINX, Karpenter"
```

### Step 5: Create GitHub Repository (if needed)
Go to GitHub and create a new repository, then:

```bash
# Add remote (replace YOUR_USERNAME and REPO_NAME)
git remote add origin https://github.com/YOUR_USERNAME/REPO_NAME.git

# Or if using SSH:
git remote add origin git@github.com:YOUR_USERNAME/REPO_NAME.git
```

### Step 6: Push to GitHub
```bash
git branch -M main
git push -u origin main
```

---

## 📋 Complete Command Sequence

```bash
# 1. Initialize (if needed)
git init

# 2. Add all files
git add .

# 3. Check status
git status

# 4. Commit
git commit -m "Initial commit: EKS infrastructure with Vault S3/KMS, NGINX Ingress, Karpenter ready"

# 5. Create repo on GitHub first, then:
git remote add origin https://github.com/YOUR_USERNAME/REPO_NAME.git

# 6. Push
git branch -M main
git push -u origin main
```

---

## ✅ What Gets Committed

**Included:**
- ✅ All Terraform code (`terraform/`)
- ✅ Kubernetes manifests (`kubernetes-manifests/`)
- ✅ Scripts (`setup.sh`, `destroy.sh`, etc.)
- ✅ Helm values (`helm-values/`)
- ✅ Documentation (README, continuation guides)
- ✅ Configuration files

**Excluded (by .gitignore):**
- ❌ Terraform state files (`*.tfstate`)
- ❌ Terraform vars with secrets (`*.tfvars` - except examples)
- ❌ `.terraform/` directory
- ❌ Secrets files
- ❌ Local environment files

---

## 🔒 Important: Secure Your Secrets

**Before pushing, make sure:**
1. ✅ No secrets in `terraform.tfvars` (use `.gitignore`)
2. ✅ No API keys or passwords in code
3. ✅ Use environment variables or secrets management for sensitive data

---

## 📝 Commit Message Examples

```bash
git commit -m "Initial commit: Production-ready EKS infrastructure"
```

Or more detailed:
```bash
git commit -m "Initial commit: EKS infrastructure with Terraform

- EKS cluster with VPC networking
- Vault with S3 backend and KMS auto-unseal
- NGINX Ingress LoadBalancer
- Karpenter autoscaling infrastructure
- Base services module (Vault, NGINX deployed)
- Complete setup/destroy automation"
```

