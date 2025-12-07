#!/bin/bash
# Remove old subnet from terraform state so new ones can be created

cd terraform/environments/sandbox

echo "Removing old subnet from state..."
terraform state rm module.vpc.aws_subnet.public[0]

echo ""
echo "✅ Done! Now run: terraform plan"

