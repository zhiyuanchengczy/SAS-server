#!/bin/bash
# ============================================================
# 07-deploy.sh — Package service code, upload to S3, deploy to instance via SSM
#
# Flow: local tar.gz → S3 → SSM RunCommand pulls and starts the service
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
source "$SCRIPT_DIR/00-env.sh"

: "${INSTANCE_ID:?Run 06-ec2.sh first}"
: "${BUCKET_NAME:?Run 01-s3.sh first}"

SERVICE_DIR="$REPO_ROOT/services/sas-job-runner"
BOOTSTRAP_S3_KEY="bootstrap/sas-job-runner.tar.gz"

echo "=== Step 7: Deploy sas-job-runner service code ==="

# ─── 7a: Package ───
echo "--- 7a: Package service code ---"
tar czf /tmp/sas-job-runner.tar.gz \
  -C "$SERVICE_DIR" \
  common.py runner.py submit_job.py install-sas.sh \
  sas-job-runner.service \
  templates/

echo "[OK] Packaged: /tmp/sas-job-runner.tar.gz"

# ─── 7b: Upload to S3 ───
echo "--- 7b: Upload to S3 ---"
aws s3 cp /tmp/sas-job-runner.tar.gz "s3://${BUCKET_NAME}/${BOOTSTRAP_S3_KEY}"
echo "[OK] Uploaded: s3://${BUCKET_NAME}/${BOOTSTRAP_S3_KEY}"

# ─── 7c: Deploy on instance via SSM RunCommand ───
echo "--- 7c: Deploy via SSM RunCommand ---"

COMMAND_ID=$(aws ssm send-command \
  --instance-ids "$INSTANCE_ID" \
  --document-name "AWS-RunShellScript" \
  --parameters "commands=[
    'set -euo pipefail',
    'aws s3 cp s3://${BUCKET_NAME}/${BOOTSTRAP_S3_KEY} /tmp/sas-job-runner.tar.gz',
    'tar xzf /tmp/sas-job-runner.tar.gz -C /opt/sas-job-runner/',
    'chmod 0755 /opt/sas-job-runner/runner.py',
    'chmod 0755 /opt/sas-job-runner/submit_job.py',
    'chmod 0755 /opt/sas-job-runner/install-sas.sh',
    'rm -f /tmp/sas-job-runner.tar.gz',
    'systemctl daemon-reload',
    'systemctl enable sas-job-runner',
    'systemctl restart sas-job-runner',
    'sleep 3',
    'systemctl status sas-job-runner --no-pager'
  ]" \
  --query 'Command.CommandId' --output text)

echo "[wait] SSM Command: $COMMAND_ID"

aws ssm wait command-executed \
  --command-id "$COMMAND_ID" \
  --instance-id "$INSTANCE_ID" 2>/dev/null || true

# Print command output
echo ""
echo "--- SSM command output ---"
aws ssm get-command-invocation \
  --command-id "$COMMAND_ID" \
  --instance-id "$INSTANCE_ID" \
  --query '{Status:Status,Output:StandardOutputContent,Error:StandardErrorContent}' \
  --output yaml

# ─── 7d: Clean up temp files ───
aws s3 rm "s3://${BUCKET_NAME}/${BOOTSTRAP_S3_KEY}"
rm -f /tmp/sas-job-runner.tar.gz
echo "[OK] Temp files cleaned up"

echo ""
echo "=== Step 7 complete ==="
echo ""
echo "Connect via SSM to check logs:"
echo "  aws ssm start-session --target $INSTANCE_ID"
echo "  sudo journalctl -u sas-job-runner -n 50 --no-pager"
