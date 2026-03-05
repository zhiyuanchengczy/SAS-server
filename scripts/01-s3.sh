#!/bin/bash
# ============================================================
# 01-s3.sh — Create S3 Bucket (encryption + versioning + block public access)
#
# Corresponding Terraform resources:
#   aws_s3_bucket.job_artifacts
#   aws_s3_bucket_server_side_encryption_configuration
#   aws_s3_bucket_public_access_block
#   aws_s3_bucket_versioning
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/00-env.sh"

echo "=== Step 1: Create S3 Bucket ==="

# Create bucket (us-east-1 does not require LocationConstraint)
if [[ "$AWS_REGION" == "us-east-1" ]]; then
  aws s3api create-bucket \
    --bucket "$BUCKET_NAME" \
    --region "$AWS_REGION"
else
  aws s3api create-bucket \
    --bucket "$BUCKET_NAME" \
    --region "$AWS_REGION" \
    --create-bucket-configuration LocationConstraint="$AWS_REGION"
fi
echo "[OK] Bucket created: $BUCKET_NAME"

# Block all public access
aws s3api put-public-access-block \
  --bucket "$BUCKET_NAME" \
  --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
echo "[OK] Public access blocked"

# Enable versioning
aws s3api put-bucket-versioning \
  --bucket "$BUCKET_NAME" \
  --versioning-configuration Status=Enabled
echo "[OK] Versioning enabled"

# Enable SSE-S3 (AES256) default encryption
aws s3api put-bucket-encryption \
  --bucket "$BUCKET_NAME" \
  --server-side-encryption-configuration \
    '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
echo "[OK] AES256 default encryption enabled"

# Tag the bucket
aws s3api put-bucket-tagging \
  --bucket "$BUCKET_NAME" \
  --tagging "TagSet=[{Key=Service,Value=sas-execution},{Key=ManagedBy,Value=manual},{Key=Name,Value=${NAME_PREFIX}-sas-artifacts},{Key=Environment,Value=dev}]"

# ─── Verify ───
echo ""
echo "--- Verification ---"
aws s3api get-bucket-encryption --bucket "$BUCKET_NAME" --query 'ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault.SSEAlgorithm' --output text
aws s3api get-public-access-block --bucket "$BUCKET_NAME" --output table
aws s3api get-bucket-versioning --bucket "$BUCKET_NAME" --output table

# Write to state
echo "export BUCKET_NAME=\"$BUCKET_NAME\"" >> "$STATE_FILE"

echo ""
echo "=== Step 1 complete ==="
