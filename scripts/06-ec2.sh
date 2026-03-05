#!/bin/bash
# ============================================================
# 06-ec2.sh — Find Rocky Linux 9 AMI + launch EC2 instance
#
# Corresponding Terraform resource:
#   aws_instance.worker
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DEPLOY_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
source "$SCRIPT_DIR/00-env.sh"

: "${SG_ID:?Run 05-sg.sh first}"
: "${SUBNET_ID:?Set SUBNET_ID in 00-env.sh}"

echo "=== Step 6: Launch EC2 Instance ==="

# ─── 6a: Find Rocky Linux 9 AMI ───
echo "--- 6a: Find Rocky Linux 9 AMI ---"
AMI_ID=$(aws ec2 describe-images \
  --owners 792107900819 \
  --filters "Name=name,Values=Rocky-9-EC2-Base-9.*-x86_64-*" \
            "Name=state,Values=available" \
            "Name=architecture,Values=x86_64" \
  --query 'sort_by(Images, &CreationDate)[-1].ImageId' \
  --output text)

if [[ -z "$AMI_ID" || "$AMI_ID" == "None" ]]; then
  echo "[ERROR] Rocky Linux 9 AMI not found. Please specify AMI_ID manually." >&2
  exit 1
fi
echo "[OK] AMI ID: $AMI_ID"

# ─── 6b: Render userdata ───
echo "--- 6b: Render userdata ---"
USERDATA_PATH="$DEPLOY_DIR/userdata.sh"
if [[ ! -f "$USERDATA_PATH" ]]; then
  echo "[ERROR] $USERDATA_PATH not found" >&2
  exit 1
fi

# Replace placeholders with actual values
sed \
  -e "s|__AWS_REGION__|${AWS_REGION}|g" \
  -e "s|__JOB_QUEUE_URL__|${JOB_QUEUE_URL}|g" \
  -e "s|__BUCKET_NAME__|${BUCKET_NAME}|g" \
  -e "s|__JOB_PREFIX__|${JOB_PREFIX}|g" \
  -e "s|__STATUS_PREFIX__|${STATUS_PREFIX}|g" \
  -e "s|__LOG_GROUP_NAME__|${LOG_GROUP_NAME}|g" \
  -e "s|__SAS_EXECUTABLE__|${SAS_EXECUTABLE}|g" \
  -e "s|__SAS_RUNTIME_TIMEOUT__|${SAS_RUNTIME_TIMEOUT_SECONDS}|g" \
  "$USERDATA_PATH" > /tmp/userdata-rendered.sh

echo "[OK] Rendered userdata to /tmp/userdata-rendered.sh"

# ─── 6c: Launch instance ───
echo "--- 6c: Launch EC2 instance ---"
INSTANCE_ID=$(aws ec2 run-instances \
  --image-id "$AMI_ID" \
  --instance-type "$INSTANCE_TYPE" \
  --subnet-id "$SUBNET_ID" \
  --security-group-ids "$SG_ID" \
  --iam-instance-profile "Name=${NAME_PREFIX}-sas-worker-profile" \
  --no-associate-public-ip-address \
  --block-device-mappings "[{
    \"DeviceName\": \"/dev/sda1\",
    \"Ebs\": {
      \"VolumeSize\": ${ROOT_VOLUME_SIZE_GB},
      \"VolumeType\": \"${ROOT_VOLUME_TYPE}\",
      \"Encrypted\": true
    }
  }]" \
  --user-data "file:///tmp/userdata-rendered.sh" \
  --tag-specifications "ResourceType=instance,Tags=[
    {Key=Service,Value=sas-execution},
    {Key=ManagedBy,Value=manual},
    {Key=Name,Value=${NAME_PREFIX}-sas-worker},
    {Key=Environment,Value=dev}
  ]" \
  --query 'Instances[0].InstanceId' --output text)

echo "[OK] Instance ID: $INSTANCE_ID"

# ─── 6d: Wait for instance to pass status checks ───
echo "--- 6d: Waiting for instance status checks ---"
aws ec2 wait instance-status-ok --instance-ids "$INSTANCE_ID"

PRIVATE_IP=$(aws ec2 describe-instances \
  --instance-ids "$INSTANCE_ID" \
  --query 'Reservations[0].Instances[0].PrivateIpAddress' \
  --output text)

echo "[OK] Instance ready"
echo "[OK] Private IP: $PRIVATE_IP"

# Write to state
{
  echo "export AMI_ID=\"$AMI_ID\""
  echo "export INSTANCE_ID=\"$INSTANCE_ID\""
  echo "export PRIVATE_IP=\"$PRIVATE_IP\""
} >> "$STATE_FILE"

rm -f /tmp/userdata-rendered.sh

echo ""
echo "=== Step 6 complete ==="
echo ""
echo "Connect via SSM:"
echo "  aws ssm start-session --target $INSTANCE_ID"
