#!/bin/bash
# ============================================================
# 05-sg.sh — Create Security Group (no inbound, outbound only)
#
# Corresponding Terraform resource:
#   aws_security_group.worker
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/00-env.sh"

: "${VPC_ID:?Set VPC_ID in 00-env.sh}"

echo "=== Step 5: Create Security Group ==="

SG_ID=$(aws ec2 create-security-group \
  --group-name "${NAME_PREFIX}-sas-worker-sg" \
  --description "No public ingress. Worker reaches AWS APIs and package mirrors via private egress path only." \
  --vpc-id "$VPC_ID" \
  --tag-specifications "ResourceType=security-group,Tags=[{Key=Service,Value=sas-execution},{Key=ManagedBy,Value=manual},{Key=Name,Value=${NAME_PREFIX}-sas-worker-sg},{Key=Environment,Value=dev}]" \
  --query 'GroupId' --output text)

echo "[OK] Security Group ID: $SG_ID"

# VPC security groups have an "allow all outbound" rule by default — no extra rule needed.
# Confirm there are zero inbound rules.

echo ""
echo "--- Verification ---"
echo "Inbound rules (should be empty):"
aws ec2 describe-security-groups --group-ids "$SG_ID" \
  --query 'SecurityGroups[0].IpPermissions' --output json
echo ""
echo "Outbound rules (should be 0.0.0.0/0 all traffic):"
aws ec2 describe-security-groups --group-ids "$SG_ID" \
  --query 'SecurityGroups[0].IpPermissionsEgress' --output json

# Write to state
echo "export SG_ID=\"$SG_ID\"" >> "$STATE_FILE"

echo ""
echo "=== Step 5 complete ==="
