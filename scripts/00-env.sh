#!/bin/bash
# ============================================================
# 00-env.sh — Shared variables (source this at the top of every script)
#
# Usage: source scripts/00-env.sh
# ============================================================
set -euo pipefail

# ─── Required: fill in before deploying ───────────────────
export AWS_REGION="us-west-2"
export AWS_ACCOUNT_ID="345594608533"
export NAME_PREFIX="triclick-dev"

export VPC_ID="vpc-xxxxxxxxx"          # ← Provided by Bradley
export SUBNET_ID="subnet-xxxxxxxxx"    # ← Provided by Bradley (private subnet)
export BUCKET_NAME="triclick-dev-sas-artifacts"  # ← Must be globally unique, adjust if needed

# ─── Optional: usually no changes needed ──────────────────
export JOB_PREFIX="sas-jobs/dev"
export STATUS_PREFIX="${JOB_PREFIX}/status"
export LOG_GROUP_NAME="/sas-execution/${NAME_PREFIX}"
export INSTANCE_TYPE="m6i.xlarge"
export ROOT_VOLUME_SIZE_GB=100
export ROOT_VOLUME_TYPE="gp3"
export SAS_EXECUTABLE="/usr/local/bin/mock-sas"
export SAS_RUNTIME_TIMEOUT_SECONDS="7200"
export ENABLE_MOCK_SAS="true"

# SQS parameters (matching Terraform variables.tf defaults)
export VISIBILITY_TIMEOUT="14400"       # 4 hours
export MESSAGE_RETENTION="345600"       # 4 days
export MAX_RECEIVE_COUNT="3"

# Tags
export COMMON_TAGS="Service=sas-execution,ManagedBy=manual,Environment=dev"

# ─── State file (scripts write actual ARNs/IDs here) ─────
export STATE_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/state.env"

# Load outputs from previous steps if state.env exists
if [[ -f "$STATE_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$STATE_FILE"
fi

echo "[env] AWS_REGION=$AWS_REGION  NAME_PREFIX=$NAME_PREFIX  BUCKET=$BUCKET_NAME"
