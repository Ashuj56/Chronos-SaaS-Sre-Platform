# GitHub Actions Secrets Required
# ─────────────────────────────────────────────────────────────
# Set these in: GitHub → Settings → Secrets and variables → Actions
#
# AWS_ACCOUNT_ID       Your 12-digit AWS account ID
#                      Used to build the ECR registry URL and IAM role ARN.
#                      Example: 123456789012
#
# No AWS_ACCESS_KEY_ID or AWS_SECRET_ACCESS_KEY are needed.
# Authentication uses OIDC (federated identity) — see infra/bootstrap/github-oidc.tf

# GitHub Environment
# ─────────────────────────────────────────────────────────────
# Create a "dev" environment in GitHub → Settings → Environments
# Optionally add required reviewers to gate terraform apply and deploys.
