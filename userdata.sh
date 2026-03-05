#!/bin/bash
# ============================================================
# userdata.sh — EC2 instance bootstrap script (runs on first boot)
#
# Placeholders (replaced by 06-ec2.sh via sed):
#   __AWS_REGION__          → us-west-2
#   __JOB_QUEUE_URL__       → SQS Job Queue URL
#   __BUCKET_NAME__         → S3 Bucket name
#   __JOB_PREFIX__          → sas-jobs/dev
#   __STATUS_PREFIX__       → sas-jobs/dev/status
#   __LOG_GROUP_NAME__      → /sas-execution/triclick-dev
#   __SAS_EXECUTABLE__      → /usr/local/bin/mock-sas
#   __SAS_RUNTIME_TIMEOUT__ → 7200
# ============================================================
set -euo pipefail

# ─── System packages ───
dnf makecache
dnf install -y python3 python3-boto3 tar gzip unzip

# ─── Directory structure ───
install -d -m 0755 /opt/sas-job-runner
install -d -m 0755 /opt/sas-job-runner/templates
install -d -m 0755 /var/lib/sas-job-runner
install -d -m 0755 /var/log/sas-job-runner

# ─── Environment config file ───
cat <<'EOF_ENV' >/etc/sas-job-runner.env
AWS_REGION=__AWS_REGION__
JOB_QUEUE_URL=__JOB_QUEUE_URL__
JOB_BUCKET=__BUCKET_NAME__
JOB_PREFIX=__JOB_PREFIX__
STATUS_PREFIX=__STATUS_PREFIX__
CLOUDWATCH_LOG_GROUP=__LOG_GROUP_NAME__
SAS_EXECUTABLE=__SAS_EXECUTABLE__
SAS_RUNTIME_TIMEOUT_SECONDS=__SAS_RUNTIME_TIMEOUT__
SAS_INSTALL_ARTIFACTS_SECRET_ARN=
SAS_LICENSE_SECRET_ARN=
EOF_ENV

# ─── Install mock-sas ───
cat <<'EOF_MOCK' >/usr/local/bin/mock-sas
#!/bin/bash
set -euo pipefail
program=""
log_file=""
print_file=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -sysin) program="$2"; shift 2 ;;
    -log)   log_file="$2"; shift 2 ;;
    -print) print_file="$2"; shift 2 ;;
    *)      shift ;;
  esac
done
mkdir -p "$(dirname "${log_file}")" "$(dirname "${print_file}")"
output_file=""
if [[ -n "${program}" ]]; then
  output_file="$(grep -E '^/\* OUTPUT_FILE=' "${program}" | head -n 1 | sed -E 's#/\* OUTPUT_FILE=([^ ]+) \*/#\1#' || true)"
fi
if [[ -n "${output_file}" ]]; then
  mkdir -p "$(dirname "${output_file}")"
  { echo "mock_output,ok"; echo "program,${program}"; } >"${output_file}"
fi
{ echo "NOTE: mock-sas executed ${program}"; echo "NOTE: output_file=${output_file}"; } >"${log_file}"
echo "Mock SAS listing for ${program}" >"${print_file}"
exit 0
EOF_MOCK
chmod 0755 /usr/local/bin/mock-sas

# ─── systemd unit file ───
cat <<'EOF_UNIT' >/etc/systemd/system/sas-job-runner.service
[Unit]
Description=SAS job runner queue worker
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
EnvironmentFile=/etc/sas-job-runner.env
WorkingDirectory=/opt/sas-job-runner
ExecStart=/usr/bin/python3 /opt/sas-job-runner/runner.py
Restart=always
RestartSec=5
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOF_UNIT

systemctl daemon-reload

# Service code (runner.py etc.) will be uploaded by 07-deploy.sh.
# userdata only prepares the base environment; it does NOT start the service.
echo "[userdata] Base environment ready. Waiting for 07-deploy.sh to upload service code."
