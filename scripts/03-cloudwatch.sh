#!/bin/bash
# ============================================================
# 03-cloudwatch.sh — Create CloudWatch Log Group (audit logs)
#
# Corresponding Terraform resource:
#   aws_cloudwatch_log_group.audit
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/00-env.sh"

echo "=== Step 3: Create CloudWatch Log Group ==="

aws logs create-log-group \
  --log-group-name "$LOG_GROUP_NAME" \
  --tags "Service=sas-execution,ManagedBy=manual,Name=${NAME_PREFIX}-sas-audit,Environment=dev"

aws logs put-retention-policy \
  --log-group-name "$LOG_GROUP_NAME" \
  --retention-in-days 30

LOG_GROUP_ARN=$(aws logs describe-log-groups \
  --log-group-name-prefix "$LOG_GROUP_NAME" \
  --query "logGroups[?logGroupName=='${LOG_GROUP_NAME}'].arn | [0]" \
  --output text)

echo "[OK] Log Group     : $LOG_GROUP_NAME"
echo "[OK] Log Group ARN : $LOG_GROUP_ARN"
echo "[OK] Retention      : 30 days"

# Write to state
echo "export LOG_GROUP_ARN=\"$LOG_GROUP_ARN\"" >> "$STATE_FILE"

echo ""
echo "=== Step 3 complete ==="
