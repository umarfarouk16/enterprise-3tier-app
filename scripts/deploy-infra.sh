#!/usr/bin/env bash
# Deploy infrastructure to AWS
set -euo pipefail

REGION="${AWS_REGION:-us-east-1}"
ENV="${ENVIRONMENT:-prod}"
PROJECT="${PROJECT_NAME:-enterprise}"
DOMAIN="${DOMAIN_NAME:-}"
CERT_ARN="${ACM_CERTIFICATE_ARN:-}"

cd "$(dirname "$0")/../infrastructure"

echo "==> Initializing Terraform..."
terraform init

echo "==> Validating..."
terraform validate

echo "==> Planning..."
terraform plan \
  -var="aws_region=$REGION" \
  -var="environment=$ENV" \
  -var="project_name=$PROJECT" \
  -var="domain_name=$DOMAIN" \
  -var="acm_certificate_arn=$CERT_ARN" \
  -out=tfplan

echo "==> Applying..."
terraform apply tfplan

echo "==> Done! Outputs:"
terraform output
