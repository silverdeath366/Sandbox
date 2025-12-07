#!/bin/bash
# Script to set up S3 backend for Terraform state
# Usage: ./setup-s3-backend.sh <aws-region> <bucket-name>

set -e

REGION=${1:-us-east-1}
BUCKET_NAME=${2:-devops-tfstate}
DYNAMODB_TABLE=${3:-devops-tfstate-lock}

echo "Setting up S3 backend for Terraform..."
echo "Region: $REGION"
echo "Bucket: $BUCKET_NAME"
echo "DynamoDB Table: $DYNAMODB_TABLE"

# Check if bucket exists - FIXED: Use head-bucket instead of ls
BUCKET_CHECK=$(aws s3api head-bucket --bucket "$BUCKET_NAME" 2>&1)
if echo "$BUCKET_CHECK" | grep -q '404\|NoSuchBucket\|Not Found'; then
    echo "Creating S3 bucket: $BUCKET_NAME"
    
    # Create bucket
    if [ "$REGION" == "us-east-1" ]; then
        aws s3api create-bucket \
            --bucket "$BUCKET_NAME" \
            --region "$REGION"
    else
        aws s3api create-bucket \
            --bucket "$BUCKET_NAME" \
            --region "$REGION" \
            --create-bucket-configuration LocationConstraint="$REGION"
    fi
    
    # Enable versioning
    aws s3api put-bucket-versioning \
        --bucket "$BUCKET_NAME" \
        --versioning-configuration Status=Enabled
    
    # Enable encryption
    aws s3api put-bucket-encryption \
        --bucket "$BUCKET_NAME" \
        --server-side-encryption-configuration '{
            "Rules": [{
                "ApplyServerSideEncryptionByDefault": {
                    "SSEAlgorithm": "AES256"
                }
            }]
        }'
    
    # Block public access
    aws s3api put-public-access-block \
        --bucket "$BUCKET_NAME" \
        --public-access-block-configuration \
        "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"
    
    # Verify it was actually created
    sleep 2
    if aws s3api head-bucket --bucket "$BUCKET_NAME" 2>&1 | grep -q '404\|NoSuchBucket'; then
        echo "ERROR: Bucket creation failed!"
        exit 1
    fi
    echo "S3 bucket created and verified: $BUCKET_NAME"
else
    echo "S3 bucket already exists: $BUCKET_NAME"
    # Verify it's accessible
    if ! aws s3api head-bucket --bucket "$BUCKET_NAME" 2>&1 | grep -q '404\|NoSuchBucket'; then
        echo "  ✅ Bucket is accessible"
    else
        echo "  ❌ WARNING: Bucket check failed, but script says it exists!"
    fi
fi

# Check if DynamoDB table exists - FIXED: Better error checking
TABLE_CHECK=$(aws dynamodb describe-table --table-name "$DYNAMODB_TABLE" --region "$REGION" 2>&1)
if echo "$TABLE_CHECK" | grep -q 'ResourceNotFoundException\|NoSuchTable'; then
    echo "Creating DynamoDB table: $DYNAMODB_TABLE"
    
    aws dynamodb create-table \
        --table-name "$DYNAMODB_TABLE" \
        --attribute-definitions AttributeName=LockID,AttributeType=S \
        --key-schema AttributeName=LockID,KeyType=HASH \
        --provisioned-throughput ReadCapacityUnits=5,WriteCapacityUnits=5 \
        --region "$REGION" \
        --tags Key=Project,Value=week-0 Key=Environment,Value=sandbox Key=ManagedBy,Value=Terraform
    
    echo "Waiting for DynamoDB table to be active..."
    aws dynamodb wait table-exists --table-name "$DYNAMODB_TABLE" --region "$REGION"
    
    # Verify it was actually created
    TABLE_STATUS=$(aws dynamodb describe-table --table-name "$DYNAMODB_TABLE" --region "$REGION" --query 'Table.TableStatus' --output text 2>&1)
    if [ "$TABLE_STATUS" == "ACTIVE" ]; then
        echo "DynamoDB table created and verified: $DYNAMODB_TABLE (Status: ACTIVE)"
    else
        echo "ERROR: Table creation may have failed. Status: $TABLE_STATUS"
        exit 1
    fi
else
    TABLE_STATUS=$(aws dynamodb describe-table --table-name "$DYNAMODB_TABLE" --region "$REGION" --query 'Table.TableStatus' --output text 2>&1)
    if [ "$TABLE_STATUS" == "ACTIVE" ]; then
        echo "DynamoDB table already exists: $DYNAMODB_TABLE (Status: ACTIVE)"
    else
        echo "DynamoDB table exists but status is: $TABLE_STATUS"
    fi
fi

# Final verification
echo ""
echo "Verifying resources..."
BUCKET_OK=$(aws s3api head-bucket --bucket "$BUCKET_NAME" 2>&1 | grep -v '404\|NoSuchBucket' && echo "OK" || echo "FAIL")
TABLE_OK=$(aws dynamodb describe-table --table-name "$DYNAMODB_TABLE" --region "$REGION" --query 'Table.TableStatus' --output text 2>&1 | grep -q "ACTIVE" && echo "OK" || echo "FAIL")

echo "S3 Bucket: $BUCKET_OK"
echo "DynamoDB Table: $TABLE_OK"

if [ "$BUCKET_OK" != "OK" ] || [ "$TABLE_OK" != "OK" ]; then
    echo ""
    echo "❌ VERIFICATION FAILED! Please check the resources manually."
    exit 1
fi

echo ""
echo "✅ S3 backend setup complete!"
echo ""
echo "Next steps:"
echo "1. Update terraform/environments/sandbox/main.tf with:"
echo "   - bucket = \"$BUCKET_NAME\""
echo "   - region = \"$REGION\""
echo "   - dynamodb_table = \"$DYNAMODB_TABLE\""
echo ""
echo "2. Run 'terraform init' in terraform/environments/sandbox/"

