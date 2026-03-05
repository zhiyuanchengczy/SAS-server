#!/bin/bash
# ============================================================
# 04-iam.sh — Create IAM Role + Worker Policy + Caller Policy + Instance Profile
#
# Corresponding Terraform resources:
#   aws_iam_role.worker
#   aws_iam_role_policy_attachment.ssm_managed_core
#   aws_iam_policy.worker  +  aws_iam_role_policy_attachment.worker
#   aws_iam_policy.caller_submitter
#   aws_iam_instance_profile.worker
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/00-env.sh"

# Check prerequisites
: "${JOB_QUEUE_ARN:?Run 02-sqs.sh first}"
: "${LOG_GROUP_ARN:?Run 03-cloudwatch.sh first}"

echo "=== Step 4: Create IAM Resources ==="

# ─── 4a: Worker Role ───
echo "--- 4a: Create Worker Role ---"

cat > /tmp/ec2-trust-policy.json << 'EOF'
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": { "Service": "ec2.amazonaws.com" },
      "Action": "sts:AssumeRole"
    }
  ]
}
EOF

aws iam create-role \
  --role-name "${NAME_PREFIX}-sas-worker-role" \
  --assume-role-policy-document file:///tmp/ec2-trust-policy.json \
  --tags "Key=Service,Value=sas-execution" "Key=ManagedBy,Value=manual" "Key=Name,Value=${NAME_PREFIX}-sas-worker-role"

echo "[OK] Worker Role created"

# ─── 4b: Worker Policy ───
echo "--- 4b: Create Worker Policy ---"

cat > /tmp/worker-policy.json << EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "SqsWorkerAccess",
      "Effect": "Allow",
      "Action": [
        "sqs:ChangeMessageVisibility",
        "sqs:DeleteMessage",
        "sqs:GetQueueAttributes",
        "sqs:GetQueueUrl",
        "sqs:ReceiveMessage"
      ],
      "Resource": "${JOB_QUEUE_ARN}"
    },
    {
      "Sid": "ArtifactBucketList",
      "Effect": "Allow",
      "Action": [
        "s3:GetBucketLocation",
        "s3:ListBucket"
      ],
      "Resource": "arn:aws:s3:::${BUCKET_NAME}"
    },
    {
      "Sid": "ArtifactObjectReadWrite",
      "Effect": "Allow",
      "Action": [
        "s3:AbortMultipartUpload",
        "s3:GetObject",
        "s3:PutObject"
      ],
      "Resource": "arn:aws:s3:::${BUCKET_NAME}/${JOB_PREFIX}/*"
    },
    {
      "Sid": "CloudWatchAuditWrite",
      "Effect": "Allow",
      "Action": [
        "logs:CreateLogStream",
        "logs:DescribeLogStreams",
        "logs:PutLogEvents"
      ],
      "Resource": [
        "${LOG_GROUP_ARN}",
        "${LOG_GROUP_ARN}:*"
      ]
    }
  ]
}
EOF

WORKER_POLICY_ARN=$(aws iam create-policy \
  --policy-name "${NAME_PREFIX}-sas-worker-policy" \
  --policy-document file:///tmp/worker-policy.json \
  --tags "Key=Service,Value=sas-execution" "Key=ManagedBy,Value=manual" "Key=Name,Value=${NAME_PREFIX}-sas-worker-policy" \
  --query 'Policy.Arn' --output text)

echo "[OK] Worker Policy ARN: $WORKER_POLICY_ARN"

# Attach Worker Policy to Role
aws iam attach-role-policy \
  --role-name "${NAME_PREFIX}-sas-worker-role" \
  --policy-arn "$WORKER_POLICY_ARN"
echo "[OK] Worker Policy attached"

# Attach SSM Managed Instance Core (enables SSM Session Manager)
aws iam attach-role-policy \
  --role-name "${NAME_PREFIX}-sas-worker-role" \
  --policy-arn "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
echo "[OK] SSM Managed Instance Core attached"

# ─── 4c: Caller / Submitter Policy ───
echo "--- 4c: Create Caller/Submitter Policy ---"

cat > /tmp/caller-policy.json << EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "SubmitJobs",
      "Effect": "Allow",
      "Action": [
        "sqs:GetQueueAttributes",
        "sqs:GetQueueUrl",
        "sqs:SendMessage"
      ],
      "Resource": "${JOB_QUEUE_ARN}"
    },
    {
      "Sid": "UploadManagedInputs",
      "Effect": "Allow",
      "Action": [ "s3:PutObject" ],
      "Resource": "arn:aws:s3:::${BUCKET_NAME}/${JOB_PREFIX}/inputs/*"
    },
    {
      "Sid": "ListManagedBucket",
      "Effect": "Allow",
      "Action": [ "s3:ListBucket" ],
      "Resource": "arn:aws:s3:::${BUCKET_NAME}"
    },
    {
      "Sid": "ReadStatusAndArtifacts",
      "Effect": "Allow",
      "Action": [ "s3:GetObject" ],
      "Resource": "arn:aws:s3:::${BUCKET_NAME}/${JOB_PREFIX}/*"
    }
  ]
}
EOF

CALLER_POLICY_ARN=$(aws iam create-policy \
  --policy-name "${NAME_PREFIX}-sas-submitter-policy" \
  --policy-document file:///tmp/caller-policy.json \
  --tags "Key=Service,Value=sas-execution" "Key=ManagedBy,Value=manual" "Key=Name,Value=${NAME_PREFIX}-sas-submitter-policy" \
  --query 'Policy.Arn' --output text)

echo "[OK] Caller Policy ARN: $CALLER_POLICY_ARN"

# ─── 4d: Instance Profile ───
echo "--- 4d: Create Instance Profile ---"

aws iam create-instance-profile \
  --instance-profile-name "${NAME_PREFIX}-sas-worker-profile"

aws iam add-role-to-instance-profile \
  --instance-profile-name "${NAME_PREFIX}-sas-worker-profile" \
  --role-name "${NAME_PREFIX}-sas-worker-role"

echo "[OK] Instance Profile created and Role attached"
echo "[wait] IAM propagation (10 seconds)..."
sleep 10

# Write to state
{
  echo "export WORKER_POLICY_ARN=\"$WORKER_POLICY_ARN\""
  echo "export CALLER_POLICY_ARN=\"$CALLER_POLICY_ARN\""
} >> "$STATE_FILE"

# Clean up temp files
rm -f /tmp/ec2-trust-policy.json /tmp/worker-policy.json /tmp/caller-policy.json

echo ""
echo "=== Step 4 complete ==="
