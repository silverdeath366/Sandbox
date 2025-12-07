#!/bin/bash
# Fix Backend Script - Moves backend from ap-southeast-1 to us-east-1

set -e

REGION="us-east-1"
BUCKET_NAME="devops-tfstate"
DYNAMODB_TABLE="devops-tfstate-lock"

echo "🔧 Fixing Backend Configuration"
echo "================================"
echo ""
echo "Your S3 bucket exists in ap-southeast-1, but you want us-east-1"
echo ""
echo "Options:"
echo "1. Delete old bucket in ap-southeast-1 and create new one in us-east-1"
echo "2. Use existing bucket (will fail if it's in wrong region)"
echo ""
read -p "Choose option (1 or 2): " OPTION

if [ "$OPTION" == "1" ]; then
    echo ""
    echo "⚠️  WARNING: This will delete the bucket in ap-southeast-1!"
    echo "   Any existing Terraform state will be lost!"
    read -p "Continue? (yes/no): " CONFIRM
    
    if [ "$CONFIRM" == "yes" ]; then
        echo ""
        echo "1. Checking if bucket exists in ap-southeast-1..."
        if aws s3api head-bucket --bucket "$BUCKET_NAME" --region ap-southeast-1 2>/dev/null; then
            echo "   Found bucket in ap-southeast-1"
            
            echo "2. Emptying bucket..."
            aws s3 rm s3://$BUCKET_NAME --recursive --region ap-southeast-1 2>/dev/null || true
            
            echo "3. Deleting bucket..."
            aws s3api delete-bucket --bucket "$BUCKET_NAME" --region ap-southeast-1 2>/dev/null || true
            
            echo "   ✅ Old bucket deleted"
        else
            echo "   No bucket found in ap-southeast-1"
        fi
        
        echo ""
        echo "4. Creating new bucket in us-east-1..."
        aws s3api create-bucket \
            --bucket "$BUCKET_NAME" \
            --region "$REGION" \
            --output text > /dev/null
        
        sleep 2
        
        aws s3api put-bucket-versioning \
            --bucket "$BUCKET_NAME" \
            --versioning-configuration Status=Enabled \
            --output text > /dev/null
        
        aws s3api put-bucket-encryption \
            --bucket "$BUCKET_NAME" \
            --server-side-encryption-configuration '{
                "Rules": [{
                    "ApplyServerSideEncryptionByDefault": {
                        "SSEAlgorithm": "AES256"
                    }
                }]
            }' \
            --output text > /dev/null
        
        aws s3api put-public-access-block \
            --bucket "$BUCKET_NAME" \
            --public-access-block-configuration \
            "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true" \
            --output text > /dev/null
        
        echo "   ✅ New bucket created in us-east-1"
        
        echo ""
        echo "5. Checking DynamoDB table..."
        TABLE_STATUS=$(aws dynamodb describe-table --table-name "$DYNAMODB_TABLE" --region "$REGION" --query 'Table.TableStatus' --output text 2>&1 || echo "NOT_FOUND")
        
        if echo "$TABLE_STATUS" | grep -q "NOT_FOUND\|ResourceNotFoundException"; then
            echo "   Creating DynamoDB table in us-east-1..."
            aws dynamodb create-table \
                --table-name "$DYNAMODB_TABLE" \
                --attribute-definitions AttributeName=LockID,AttributeType=S \
                --key-schema AttributeName=LockID,KeyType=HASH \
                --provisioned-throughput ReadCapacityUnits=5,WriteCapacityUnits=5 \
                --region "$REGION" \
                --tags Key=Project,Value=week-0 Key=Environment,Value=sandbox Key=ManagedBy,Value=Terraform \
                --output text > /dev/null
            
            echo "   Waiting for table to be active..."
            aws dynamodb wait table-exists --table-name "$DYNAMODB_TABLE" --region "$REGION"
            echo "   ✅ DynamoDB table created"
        else
            echo "   ✅ DynamoDB table already exists in us-east-1"
        fi
        
        echo ""
        echo "✅ Backend fixed! Now run: ./setup.sh"
    else
        echo "Aborted."
        exit 0
    fi
else
    echo ""
    echo "Keeping existing configuration. Make sure bucket and table are in us-east-1"
    exit 0
fi

