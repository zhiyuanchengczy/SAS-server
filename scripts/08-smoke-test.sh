#!/bin/bash
# ============================================================
# 08-smoke-test.sh — Submit a smoke_test job and verify end-to-end
# ============================================================
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
source "$SCRIPT_DIR/00-env.sh"

: "${JOB_QUEUE_URL:?Run 02-sqs.sh first}"
: "${BUCKET_NAME:?Run 01-s3.sh first}"

echo "=== Step 8: Smoke Test ==="

# ─── 8a: Submit job ───
echo "--- 8a: Submit smoke_test job ---"
SUBMIT_OUTPUT=$(python3 "$REPO_ROOT/services/sas-job-runner/submit_job.py" submit \
  --region "$AWS_REGION" \
  --queue-url "$JOB_QUEUE_URL" \
  --bucket "$BUCKET_NAME" \
  --job-prefix "$JOB_PREFIX" \
  --template-id smoke_test \
  --requested-by "manual-deploy-test" \
  --param message="hello-dev")

echo "$SUBMIT_OUTPUT"

JOB_ID=$(echo "$SUBMIT_OUTPUT" | python3 -c "import sys,json; print(json.load(sys.stdin)['job_id'])")
STATUS_URI=$(echo "$SUBMIT_OUTPUT" | python3 -c "import sys,json; print(json.load(sys.stdin)['status_s3_uri'])")

echo ""
echo "[OK] Job ID     : $JOB_ID"
echo "[OK] Status URI : $STATUS_URI"

# ─── 8b: Wait for completion ───
echo ""
echo "--- 8b: Waiting for job to complete (up to 5 minutes) ---"
WAIT_OUTPUT=$(python3 "$REPO_ROOT/services/sas-job-runner/submit_job.py" wait \
  --region "$AWS_REGION" \
  --status-s3-uri "$STATUS_URI" \
  --poll-interval-seconds 10 \
  --timeout-seconds 300)

echo "$WAIT_OUTPUT"

STATUS=$(echo "$WAIT_OUTPUT" | python3 -c "import sys,json; print(json.load(sys.stdin)['status'])")

# ─── 8c: Verify ───
echo ""
echo "--- 8c: Verify results ---"

echo "Artifacts:"
aws s3 ls "s3://${BUCKET_NAME}/${JOB_PREFIX}/jobs/${JOB_ID}/" --recursive

echo ""
echo "DLQ message count (should be 0):"
aws sqs get-queue-attributes \
  --queue-url "$DLQ_URL" \
  --attribute-names ApproximateNumberOfMessages \
  --query 'Attributes.ApproximateNumberOfMessages' --output text

echo ""
echo "Audit log (last 5 entries):"
aws logs filter-log-events \
  --log-group-name "$LOG_GROUP_NAME" \
  --limit 5 \
  --query 'events[].message' --output text

echo ""
if [[ "$STATUS" == "succeeded" ]]; then
  echo "========================================="
  echo "  SMOKE TEST PASSED"
  echo "========================================="
else
  echo "========================================="
  echo "  SMOKE TEST FAILED (status=$STATUS)"
  echo "========================================="
  exit 1
fi
