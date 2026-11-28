#!/usr/bin/env bash
# Deploy infrastructure to AWS
set -euo pipefail

REGION="${AWS_REGION:-us-east-1}"
ENV="${ENVIRONMENT:-prod}"
PROJECT="${PROJECT_NAME:-enterprise}"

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
  -out=tfplan

echo "==> Applying..."
terraform apply tfplan

echo "==> Done! Outputs:"
terraform output
