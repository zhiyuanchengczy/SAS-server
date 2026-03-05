#!/bin/bash
# ============================================================
# 02-sqs.sh — Create SQS Job Queue + Dead Letter Queue
#
# Corresponding Terraform resources:
#   aws_sqs_queue.job_dlq
#   aws_sqs_queue.job_queue
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/00-env.sh"

echo "=== Step 2: Create SQS Queues ==="

# ─── 2a: Dead Letter Queue ───
echo "--- 2a: Create DLQ ---"
DLQ_URL=$(aws sqs create-queue \
  --queue-name "${NAME_PREFIX}-sas-jobs-dlq" \
  --attributes "{
    \"MessageRetentionPeriod\": \"${MESSAGE_RETENTION}\",
    \"SqsManagedSseEnabled\": \"true\"
  }" \
  --tags "Service=sas-execution,ManagedBy=manual,Name=${NAME_PREFIX}-sas-jobs-dlq" \
  --query 'QueueUrl' --output text)

DLQ_ARN=$(aws sqs get-queue-attributes \
  --queue-url "$DLQ_URL" \
  --attribute-names QueueArn \
  --query 'Attributes.QueueArn' --output text)

echo "[OK] DLQ URL : $DLQ_URL"
echo "[OK] DLQ ARN : $DLQ_ARN"

# ─── 2b: Main Job Queue ───
echo "--- 2b: Create Job Queue ---"
REDRIVE_POLICY="{\\\"deadLetterTargetArn\\\":\\\"${DLQ_ARN}\\\",\\\"maxReceiveCount\\\":\\\"${MAX_RECEIVE_COUNT}\\\"}"

JOB_QUEUE_URL=$(aws sqs create-queue \
  --queue-name "${NAME_PREFIX}-sas-jobs" \
  --attributes "{
    \"VisibilityTimeout\": \"${VISIBILITY_TIMEOUT}\",
    \"MessageRetentionPeriod\": \"${MESSAGE_RETENTION}\",
    \"SqsManagedSseEnabled\": \"true\",
    \"RedrivePolicy\": \"${REDRIVE_POLICY}\"
  }" \
  --tags "Service=sas-execution,ManagedBy=manual,Name=${NAME_PREFIX}-sas-jobs" \
  --query 'QueueUrl' --output text)

JOB_QUEUE_ARN=$(aws sqs get-queue-attributes \
  --queue-url "$JOB_QUEUE_URL" \
  --attribute-names QueueArn \
  --query 'Attributes.QueueArn' --output text)

echo "[OK] Job Queue URL : $JOB_QUEUE_URL"
echo "[OK] Job Queue ARN : $JOB_QUEUE_ARN"

# ─── Verify ───
echo ""
echo "--- Verification ---"
aws sqs get-queue-attributes --queue-url "$JOB_QUEUE_URL" --attribute-names All --output table

# Write to state
{
  echo "export DLQ_URL=\"$DLQ_URL\""
  echo "export DLQ_ARN=\"$DLQ_ARN\""
  echo "export JOB_QUEUE_URL=\"$JOB_QUEUE_URL\""
  echo "export JOB_QUEUE_ARN=\"$JOB_QUEUE_ARN\""
} >> "$STATE_FILE"

echo ""
echo "=== Step 2 complete ==="
