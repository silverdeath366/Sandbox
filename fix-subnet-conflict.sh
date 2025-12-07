#!/bin/bash
# Fix subnet CIDR conflict by removing old subnet resources from state

cd terraform/environments/sandbox

echo "Checking terraform state for old subnet resources..."
terraform state list | grep -i subnet

echo ""
echo "If you see old subnet resources above, remove them with:"
echo "  terraform state rm module.vpc.aws_subnet.public"
echo "  terraform state rm module.vpc.aws_subnet.private"
echo ""
echo "Then run: terraform plan"

