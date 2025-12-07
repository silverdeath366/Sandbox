#!/bin/bash
# Fixed S3 Backend Setup Script - Actually Creates Resources and Verifies Them
# Usage: ./setup-s3-backend-fixed.sh

set -e

REGION="us-east-1"
BUCKET_NAME="devops-tfstate"
DYNAMODB_TABLE="devops-tfstate-lock"

echo "🔧 Setting up S3 backend for Terraform..."
echo "Region: $REGION"
echo "Bucket: $BUCKET_NAME"
echo "DynamoDB Table: $DYNAMODB_TABLE"
echo ""

# Check if bucket exists - FIXED VERSION
echo "1. Checking S3 bucket..."
BUCKET_EXISTS=$(aws s3api head-bucket --bucket "$BUCKET_NAME" 2>&1 || echo "NOT_EXISTS")

if [ "$BUCKET_EXISTS" == "NOT_EXISTS" ] || echo "$BUCKET_EXISTS" | grep -q "404\|NoSuchBucket\|Not Found"; then
    echo "   ❌ Bucket does NOT exist. Creating..."
    
    # Create bucket
    if [ "$REGION" == "us-east-1" ]; then
        aws s3api create-bucket \
            --bucket "$BUCKET_NAME" \
            --region "$REGION" \
            --output text && echo "   ✅ Bucket creation command sent"
    else
        aws s3api create-bucket \
            --bucket "$BUCKET_NAME" \
            --region "$REGION" \
            --create-bucket-configuration LocationConstraint="$REGION" \
            --output text && echo "   ✅ Bucket creation command sent"
    fi
    
    # Wait a moment
    sleep 2
    
    # Enable versioning
    echo "   Enabling versioning..."
    aws s3api put-bucket-versioning \
        --bucket "$BUCKET_NAME" \
        --versioning-configuration Status=Enabled \
        --output text && echo "   ✅ Versioning enabled"
    
    # Enable encryption
    echo "   Enabling encryption..."
    aws s3api put-bucket-encryption \
        --bucket "$BUCKET_NAME" \
        --server-side-encryption-configuration '{
            "Rules": [{
                "ApplyServerSideEncryptionByDefault": {
                    "SSEAlgorithm": "AES256"
                }
            }]
        }' \
        --output text && echo "   ✅ Encryption enabled"
    
    # Block public access
    echo "   Blocking public access..."
    aws s3api put-public-access-block \
        --bucket "$BUCKET_NAME" \
        --public-access-block-configuration \
        "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true" \
        --output text && echo "   ✅ Public access blocked"
    
    # Verify it was created
    if aws s3api head-bucket --bucket "$BUCKET_NAME" 2>&1 | grep -vq "404\|NoSuchBucket"; then
        echo "   ✅ S3 bucket created and verified: $BUCKET_NAME"
    else
        echo "   ❌ ERROR: Bucket creation may have failed. Please check manually."
        exit 1
    fi
else
    echo "   ✅ S3 bucket already exists: $BUCKET_NAME"
fi

echo ""

# Check DynamoDB table - FIXED VERSION
echo "2. Checking DynamoDB table..."
TABLE_EXISTS=$(aws dynamodb describe-table --table-name "$DYNAMODB_TABLE" --region "$REGION" 2>&1 || echo "NOT_EXISTS")

if echo "$TABLE_EXISTS" | grep -q "ResourceNotFoundException\|NOT_EXISTS"; then
    echo "   ❌ Table does NOT exist. Creating..."
    
    aws dynamodb create-table \
        --table-name "$DYNAMODB_TABLE" \
        --attribute-definitions AttributeName=LockID,AttributeType=S \
        --key-schema AttributeName=LockID,KeyType=HASH \
        --provisioned-throughput ReadCapacityUnits=5,WriteCapacityUnits=5 \
        --region "$REGION" \
        --tags Key=Project,Value=week-0 Key=Environment,Value=sandbox Key=ManagedBy,Value=Terraform \
        --output text && echo "   ✅ Table creation command sent"
    
    echo "   Waiting for table to be active (this may take 30-60 seconds)..."
    aws dynamodb wait table-exists --table-name "$DYNAMODB_TABLE" --region "$REGION"
    
    # Verify it was created
    TABLE_STATUS=$(aws dynamodb describe-table --table-name "$DYNAMODB_TABLE" --region "$REGION" --query 'Table.TableStatus' --output text 2>&1)
    if [ "$TABLE_STATUS" == "ACTIVE" ]; then
        echo "   ✅ DynamoDB table created and verified: $DYNAMODB_TABLE (Status: ACTIVE)"
    else
        echo "   ❌ ERROR: Table creation may have failed. Status: $TABLE_STATUS"
        exit 1
    fi
else
    TABLE_STATUS=$(aws dynamodb describe-table --table-name "$DYNAMODB_TABLE" --region "$REGION" --query 'Table.TableStatus' --output text 2>&1)
    echo "   ✅ DynamoDB table already exists: $DYNAMODB_TABLE (Status: $TABLE_STATUS)"
fi

echo ""
echo "=========================================="
echo "✅ S3 BACKEND SETUP COMPLETE!"
echo "=========================================="
echo ""
echo "📋 Verification:"
echo "   S3 Bucket: $BUCKET_NAME"
aws s3api head-bucket --bucket "$BUCKET_NAME" 2>&1 | grep -q "404\|NoSuchBucket" && echo "   ❌ Bucket NOT found!" || echo "   ✅ Bucket exists"

echo "   DynamoDB Table: $DYNAMODB_TABLE"
TABLE_STATUS=$(aws dynamodb describe-table --table-name "$DYNAMODB_TABLE" --region "$REGION" --query 'Table.TableStatus' --output text 2>&1)
[ "$TABLE_STATUS" == "ACTIVE" ] && echo "   ✅ Table exists (Status: $TABLE_STATUS)" || echo "   ❌ Table NOT found or not active!"

echo ""
echo "Next step: Run 'terraform init' in terraform/environments/sandbox/"

