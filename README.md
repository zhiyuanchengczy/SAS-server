# SAS Execution Service — Dev Environment Manual Deployment

**Account:** 345594608533 (hillresearch_tech)
**Region:** us-west-2
**Reviewer:** Bradley / Alex

> Bradley will write Terraform code for account 618951595105. This directory is for manually creating resources on 345594608533.

## Architecture

```
  TriClick / CI / Operators
  ─── IAM Auth ──▶ SQS Job Queue ──(3 failures)──▶ SQS DLQ
                        │
                        ▼
                  EC2 Worker (private subnet, no public IP)
                  Rocky Linux 9 / sas-job-runner / mock-sas
                        │
                  ┌─────┴─────┐
                  ▼           ▼
              S3 Bucket    CloudWatch
           (status+artifacts) (audit logs)
```

## File Layout

```
manual-deploy/
├── README.md                  ← This file
├── userdata.sh                ← EC2 bootstrap script (installs packages + mock-sas + systemd unit)
├── state.env                  ← Auto-generated; stores ARNs/IDs from each step (do not edit manually)
└── scripts/
    ├── 00-env.sh              ← Shared variables (edit VPC_ID, SUBNET_ID, etc. before deploying)
    ├── 01-s3.sh               ← Create S3 Bucket (encryption + versioning + block public access)
    ├── 02-sqs.sh              ← Create SQS Dead Letter Queue + Job Queue (with redrive policy)
    ├── 03-cloudwatch.sh       ← Create CloudWatch Log Group (30-day retention)
    ├── 04-iam.sh              ← Create IAM Role / Worker Policy / Caller Policy / Instance Profile
    ├── 05-sg.sh               ← Create Security Group (no inbound, outbound only)
    ├── 06-ec2.sh              ← Find Rocky Linux 9 AMI + launch EC2 instance
    ├── 07-deploy.sh           ← Package sas-job-runner code and deploy to instance via SSM
    ├── 08-smoke-test.sh       ← Submit a smoke_test job and verify end-to-end
    └── 99-teardown.sh         ← Delete all resources in reverse order (requires confirmation)
```

## Usage

### 0. Prerequisites

1. Install and configure AWS CLI v2. Verify `aws sts get-caller-identity` shows the correct account.
2. Edit `scripts/00-env.sh` — fill in `VPC_ID` and `SUBNET_ID` (provided by Bradley), confirm `BUCKET_NAME`.
3. Confirm the private subnet has outbound access to S3, SQS, CloudWatch Logs, and SSM.

### 1. Run steps in order

```bash
cd manual-deploy

bash scripts/01-s3.sh
bash scripts/02-sqs.sh
bash scripts/03-cloudwatch.sh
bash scripts/04-iam.sh
bash scripts/05-sg.sh
bash scripts/06-ec2.sh
bash scripts/07-deploy.sh
bash scripts/08-smoke-test.sh
```

Each script:
- Sources `00-env.sh` to load shared variables and outputs from previous steps
- Writes key IDs/ARNs to `state.env` after completion
- Prints verification results

### 2. Teardown / Rollback

```bash
bash scripts/99-teardown.sh
```

Type `YES` to confirm. Resources are deleted in reverse order.

## Terraform Resource Mapping

| Script | AWS Resources Created | Terraform Equivalent |
|---|---|---|
| 01-s3.sh | S3 Bucket + Encryption + Public Block + Versioning | `aws_s3_bucket.*` (4) |
| 02-sqs.sh | SQS DLQ + Job Queue (Redrive) | `aws_sqs_queue.*` (2) |
| 03-cloudwatch.sh | CloudWatch Log Group | `aws_cloudwatch_log_group.audit` |
| 04-iam.sh | Role + Worker Policy + SSM attachment + Caller Policy + Instance Profile | `aws_iam_*` (6) |
| 05-sg.sh | Security Group | `aws_security_group.worker` |
| 06-ec2.sh | EC2 Instance | `aws_instance.worker` |

## Information to Share with Bradley After Completion

After all steps are done, `state.env` will contain all resource ARNs/IDs. Share the following with Bradley:

- S3 Bucket Name
- SQS Job Queue URL / ARN
- SQS DLQ URL
- CloudWatch Log Group Name
- EC2 Instance ID / Private IP
- Security Group ID
- IAM Worker Role ARN
- IAM Submitter Policy ARN (callers need this policy attached)

## Security Design

- EC2 in private subnet, no public IP
- Security Group: zero inbound rules
- S3: all public access blocked + AES256 encryption + versioning
- SQS: SSE encryption enabled
- EBS root volume: encrypted
- IAM: least privilege (Worker can only receive messages / read-write S3 / write logs; Caller can only send messages / upload inputs / read results)
- Management via SSM Session Manager — no SSH, no key pair

## Estimated Monthly Cost

| Resource | Cost |
|---|---|
| EC2 m6i.xlarge (on-demand 24/7) | ~$140 |
| EBS gp3 100 GiB | ~$8 |
| S3 / SQS / CloudWatch | < $3 |
| **Total** | **~$150** |

When not in use, stop the instance (`aws ec2 stop-instances`) to reduce cost to ~$8/month (EBS only).
