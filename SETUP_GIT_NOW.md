# Git Setup - Commands to Run

## 🚀 Quick Setup (Copy & Paste These Commands)

### Step 1: Initialize Git Repository
```bash
git init
```

### Step 2: Check What Will Be Added
```bash
git status
```

### Step 3: Add All Files (respects .gitignore)
```bash
git add .
```

### Step 4: Verify What's Staged
```bash
git status
```

### Step 5: Create Initial Commit
```bash
git commit -m "Initial commit: EKS infrastructure with Vault S3/KMS, NGINX Ingress, Karpenter ready"
```

### Step 6: Create GitHub Repository
**Go to GitHub.com and:**
1. Click "New repository"
2. Name it (e.g., `devops-sandbox` or `eks-infrastructure`)
3. **DON'T initialize with README** (we already have code)
4. Copy the repository URL

### Step 7: Add Remote (Replace YOUR_USERNAME and REPO_NAME)
```bash
# HTTPS (easier)
git remote add origin https://github.com/YOUR_USERNAME/REPO_NAME.git

# OR SSH (if you have SSH keys set up)
git remote add origin git@github.com:YOUR_USERNAME/REPO_NAME.git
```

### Step 8: Push to GitHub
```bash
git branch -M main
git push -u origin main
```

---

## 📋 All Commands in One Block (Copy All)

```bash
# Initialize git
git init

# Add all files (respects .gitignore)
git add .

# Check what's staged
git status

# Commit
git commit -m "Initial commit: EKS infrastructure with Vault S3/KMS, NGINX Ingress, Karpenter ready

- EKS cluster with VPC networking (us-east-1)
- Vault with S3 backend and KMS auto-unseal
- NGINX Ingress LoadBalancer (tested and working)
- Karpenter autoscaling infrastructure (ready to deploy)
- Base services module
- Complete setup/destroy automation
- Terraform modules (VPC, EKS, base-services, vault-storage)"

# Add remote (REPLACE YOUR_USERNAME and REPO_NAME)
git remote add origin https://github.com/YOUR_USERNAME/REPO_NAME.git

# Push
git branch -M main
git push -u origin main
```

---

## ✅ What Gets Committed

**✅ Included:**
- All Terraform code (`terraform/`)
- Kubernetes manifests (`kubernetes-manifests/`)
- Scripts (`setup.sh`, `destroy.sh`, etc.)
- Helm values (`helm-values/`)
- Documentation (`CONTINUATION_GUIDE.md`, `QUICK_START_NEXT_SESSION.md`)
- `.gitignore` file

**❌ Excluded (by .gitignore):**
- Terraform state files (`.tfstate`)
- Terraform vars with secrets (`*.tfvars`)
- `.terraform/` directory
- Secrets files
- Local environment files

---

## 🔒 Security Check

**Before pushing, verify:**
```bash
# Check if any secrets are being committed
git status

# If you see terraform.tfvars, make sure it's ignored:
grep -i "terraform.tfvars" .gitignore
```

**Your .gitignore already excludes:**
- ✅ `*.tfvars` (except examples)
- ✅ `*.tfstate` files
- ✅ Secrets directory
- ✅ Environment files

---

## 🎯 After Pushing

Your code is now safe on GitHub! You can:
- Clone it anywhere
- Share it with others
- Restore it if needed
- Track changes going forward

---

**Run these commands now to backup your code!**

