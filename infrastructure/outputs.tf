output "artifacts_bucket" {
  description = "S3 bucket for deployment artifacts (frontend.tar.gz, backend.tar.gz)"
  value       = aws_s3_bucket.artifacts.bucket
}

output "public_alb_dns" {
  description = "Public ALB DNS name"
  value       = aws_lb.public.dns_name
}

output "internal_alb_dns" {
  description = "Internal ALB DNS name (app tier)"
  value       = aws_lb.internal.dns_name
}

output "db_endpoint" {
  description = "RDS PostgreSQL endpoint"
  value       = aws_db_instance.main.endpoint
}

output "rds_endpoint" {
  description = "RDS PostgreSQL endpoint (direct connection)"
  value       = aws_db_instance.main.address
}

output "redis_config_endpoint" {
  description = "ElastiCache Redis cluster configuration endpoint"
  value       = aws_elasticache_replication_group.redis.configuration_endpoint_address
}

output "vpc_id" {
  value = aws_vpc.main.id
}

output "public_subnet_ids" {
  value = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  value = aws_subnet.private[*].id
}

output "isolated_subnet_ids" {
  value = aws_subnet.isolated[*].id
}

output "kms_key_arn" {
  description = "KMS key ARN used for encryption"
  value       = aws_kms_key.main.arn
}

output "db_secret_arn" {
  description = "Secrets Manager ARN for DB credentials"
  value       = aws_secretsmanager_secret.db_password.arn
  sensitive   = true
}

output "sns_alerts_arn" {
  description = "SNS topic ARN for CloudWatch alarms"
  value       = aws_sns_topic.alerts.arn
}

output "cloudwatch_dashboard_url" {
  description = "CloudWatch dashboard URL"
  value       = "https://${var.aws_region}.console.aws.amazon.com/cloudwatch/home?region=${var.aws_region}#dashboards:name=${aws_cloudwatch_dashboard.main.dashboard_name}"
}

output "cloudfront_domain" {
  description = "CloudFront distribution domain name"
  value       = aws_cloudfront_distribution.main.domain_name
}

output "cloudfront_distribution_id" {
  description = "CloudFront distribution ID"
  value       = aws_cloudfront_distribution.main.id
}

output "waf_web_acl_arn" {
  description = "WAF WebACL ARN attached to CloudFront"
  value       = aws_wafv2_web_acl.main.arn
}

output "route53_name_servers" {
  description = "Name servers to set at your domain registrar"
  value       = aws_route53_zone.main.name_servers
}

