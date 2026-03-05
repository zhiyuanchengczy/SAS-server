#!/bin/bash
# ============================================================
# 99-teardown.sh — Tear down all manually created resources (reverse order)
#
# !! DESTRUCTIVE !! Requires confirmation before proceeding
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/00-env.sh"

echo "============================================"
echo "  WARNING: About to delete ALL dev resources"
echo "  Account: $AWS_ACCOUNT_ID"
echo "  Prefix:  $NAME_PREFIX"
echo "============================================"
echo ""
read -r -p "Type YES to confirm deletion: " CONFIRM
if [[ "$CONFIRM" != "YES" ]]; then
  echo "Cancelled."
  exit 0
fi

echo ""

# ─── 1. Terminate EC2 instance ───
if [[ -n "${INSTANCE_ID:-}" ]]; then
  echo "[1/6] Terminating EC2 instance: $INSTANCE_ID"
  aws ec2 terminate-instances --instance-ids "$INSTANCE_ID" || true
  echo "      Waiting for termination..."
  aws ec2 wait instance-terminated --instance-ids "$INSTANCE_ID" || true
  echo "      [OK]"
else
  echo "[1/6] Skipping EC2 (no INSTANCE_ID)"
fi

# ─── 2. Delete Security Group ───
if [[ -n "${SG_ID:-}" ]]; then
  echo "[2/6] Deleting security group: $SG_ID"
  # SG deletion may need retries while ENI is being released
  for i in 1 2 3; do
    aws ec2 delete-security-group --group-id "$SG_ID" 2>/dev/null && break
    echo "      Retrying ($i/3)..."
    sleep 15
  done
  echo "      [OK]"
else
  echo "[2/6] Skipping security group (no SG_ID)"
fi

# ─── 3. Delete IAM resources ───
echo "[3/6] Deleting IAM resources"

# Instance Profile
aws iam remove-role-from-instance-profile \
  --instance-profile-name "${NAME_PREFIX}-sas-worker-profile" \
  --role-name "${NAME_PREFIX}-sas-worker-role" 2>/dev/null || true
aws iam delete-instance-profile \
  --instance-profile-name "${NAME_PREFIX}-sas-worker-profile" 2>/dev/null || true

# Detach policies
aws iam detach-role-policy \
  --role-name "${NAME_PREFIX}-sas-worker-role" \
  --policy-arn "${WORKER_POLICY_ARN:-arn:aws:iam::${AWS_ACCOUNT_ID}:policy/${NAME_PREFIX}-sas-worker-policy}" 2>/dev/null || true
aws iam detach-role-policy \
  --role-name "${NAME_PREFIX}-sas-worker-role" \
  --policy-arn "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore" 2>/dev/null || true

# Delete Role
aws iam delete-role --role-name "${NAME_PREFIX}-sas-worker-role" 2>/dev/null || true

# Delete Policies
aws iam delete-policy \
  --policy-arn "${WORKER_POLICY_ARN:-arn:aws:iam::${AWS_ACCOUNT_ID}:policy/${NAME_PREFIX}-sas-worker-policy}" 2>/dev/null || true
aws iam delete-policy \
  --policy-arn "${CALLER_POLICY_ARN:-arn:aws:iam::${AWS_ACCOUNT_ID}:policy/${NAME_PREFIX}-sas-submitter-policy}" 2>/dev/null || true

echo "      [OK]"

# ─── 4. Delete CloudWatch Log Group ───
echo "[4/6] Deleting CloudWatch Log Group: $LOG_GROUP_NAME"
aws logs delete-log-group --log-group-name "$LOG_GROUP_NAME" 2>/dev/null || true
echo "      [OK]"

# ─── 5. Delete SQS queues ───
echo "[5/6] Deleting SQS queues"
if [[ -n "${JOB_QUEUE_URL:-}" ]]; then
  aws sqs delete-queue --queue-url "$JOB_QUEUE_URL" || true
fi
if [[ -n "${DLQ_URL:-}" ]]; then
  aws sqs delete-queue --queue-url "$DLQ_URL" || true
fi
echo "      [OK]"

# ─── 6. Empty and delete S3 Bucket ───
echo "[6/6] Emptying and deleting S3 Bucket: $BUCKET_NAME"
echo "      Removing versioned objects..."
aws s3api list-object-versions --bucket "$BUCKET_NAME" \
  --query '{Objects: Versions[].{Key:Key,VersionId:VersionId}}' --output json \
  | python3 -c "
import sys, json, boto3
data = json.load(sys.stdin)
objects = data.get('Objects')
if not objects:
    sys.exit(0)
s3 = boto3.client('s3')
s3.delete_objects(Bucket='${BUCKET_NAME}', Delete={'Objects': objects})
" 2>/dev/null || true

aws s3api list-object-versions --bucket "$BUCKET_NAME" \
  --query '{Objects: DeleteMarkers[].{Key:Key,VersionId:VersionId}}' --output json \
  | python3 -c "
import sys, json, boto3
data = json.load(sys.stdin)
objects = data.get('Objects')
if not objects:
    sys.exit(0)
s3 = boto3.client('s3')
s3.delete_objects(Bucket='${BUCKET_NAME}', Delete={'Objects': objects})
" 2>/dev/null || true

aws s3api delete-bucket --bucket "$BUCKET_NAME" 2>/dev/null || true
echo "      [OK]"

# ─── Clean up state file ───
rm -f "$STATE_FILE"

echo ""
echo "============================================"
echo "  All resources deleted"
echo "============================================"
