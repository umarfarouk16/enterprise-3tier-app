# ─── RDS PostgreSQL ───────────────────────────────────────────────────────────
resource "aws_db_subnet_group" "aurora" {
  name       = "${local.prefix}-aurora-subnet-group"
  subnet_ids = aws_subnet.isolated[*].id
  tags       = { Name = "${local.prefix}-aurora-subnet-group" }
}

resource "random_password" "db" {
  length  = 32
  special = false
}

resource "aws_db_instance" "main" {
  identifier        = "${local.prefix}-postgres"
  engine            = "postgres"
  engine_version    = "15.4"
  instance_class    = var.db_instance_class
  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true
  kms_key_id        = aws_kms_key.main.arn

  db_name  = var.db_name
  username = var.db_username
  password = random_password.db.result

  db_subnet_group_name   = aws_db_subnet_group.aurora.name
  vpc_security_group_ids = [aws_security_group.aurora.id]

  backup_retention_period   = 14
  backup_window             = "02:00-03:00"
  maintenance_window        = "sun:04:00-sun:05:00"
  deletion_protection       = true
  skip_final_snapshot       = false
  final_snapshot_identifier = "${local.prefix}-postgres-final"

  enabled_cloudwatch_logs_exports = ["postgresql"]

  monitoring_interval = 60
  monitoring_role_arn = aws_iam_role.rds_monitoring.arn

  performance_insights_enabled          = true
  performance_insights_kms_key_id       = aws_kms_key.main.arn
  performance_insights_retention_period = 7

  auto_minor_version_upgrade = true
  copy_tags_to_snapshot      = true

  tags = { Name = "${local.prefix}-postgres" }
}

# ─── RDS Proxy ────────────────────────────────────────────────────────────────
resource "aws_db_proxy" "main" {
  name                   = "${local.prefix}-db-proxy"
  debug_logging          = false
  engine_family          = "POSTGRESQL"
  idle_client_timeout    = 1800
  require_tls            = true
  role_arn               = aws_iam_role.rds_proxy.arn
  vpc_security_group_ids = [aws_security_group.rds_proxy.id]
  vpc_subnet_ids         = aws_subnet.isolated[*].id

  auth {
    auth_scheme               = "SECRETS"
    secret_arn                = aws_secretsmanager_secret.db_password.arn
    iam_auth                  = "REQUIRED"
    client_password_auth_type = "POSTGRES_SCRAM_SHA_256"
  }

  tags = { Name = "${local.prefix}-db-proxy" }
}

resource "aws_db_proxy_default_target_group" "main" {
  db_proxy_name = aws_db_proxy.main.name

  connection_pool_config {
    connection_borrow_timeout    = 120
    max_connections_percent      = 100
    max_idle_connections_percent = 50
  }
}

resource "aws_db_proxy_target" "main" {
  db_instance_identifier = aws_db_instance.main.id
  db_proxy_name          = aws_db_proxy.main.name
  target_group_name      = aws_db_proxy_default_target_group.main.name
}

# ─── ElastiCache Redis (Cluster Mode) ─────────────────────────────────────────
resource "aws_elasticache_subnet_group" "redis" {
  name       = "${local.prefix}-redis-subnet-group"
  subnet_ids = aws_subnet.isolated[*].id
  tags       = { Name = "${local.prefix}-redis-subnet-group" }
}

resource "aws_elasticache_replication_group" "redis" {
  replication_group_id        = "${local.prefix}-cache"
  description                 = "Enterprise Redis cluster with auto-scaled shards"
  node_type                   = var.redis_node_type
  num_node_groups             = var.redis_num_shards
  replicas_per_node_group     = var.redis_replicas
  port                        = 6379
  parameter_group_name        = aws_elasticache_parameter_group.redis.name
  subnet_group_name           = aws_elasticache_subnet_group.redis.name
  security_group_ids          = [aws_security_group.redis.id]
  at_rest_encryption_enabled  = true
  transit_encryption_enabled  = true
  kms_key_id                  = aws_kms_key.main.arn
  automatic_failover_enabled  = true
  multi_az_enabled            = true
  auto_minor_version_upgrade  = true
  snapshot_retention_limit    = 5
  snapshot_window             = "03:00-04:00"
  maintenance_window          = "sun:05:00-sun:06:00"

  log_delivery_configuration {
    destination      = aws_cloudwatch_log_group.redis_slow_logs.name
    destination_type = "cloudwatch-logs"
    log_format       = "json"
    log_type         = "slow-log"
  }

  tags = { Name = "${local.prefix}-redis" }
}

resource "aws_elasticache_parameter_group" "redis" {
  family = "redis7"
  name   = "${local.prefix}-redis-params"

  parameter {
    name  = "maxmemory-policy"
    value = "allkeys-lru"
  }
  parameter {
    name  = "cluster-enabled"
    value = "yes"
  }
}

resource "aws_cloudwatch_log_group" "redis_slow_logs" {
  name              = "/aws/elasticache/${local.prefix}/slow-logs"
  retention_in_days = 14
  kms_key_id        = aws_kms_key.main.arn
}

# ─── AWS Backup ───────────────────────────────────────────────────────────────
resource "aws_backup_vault" "main" {
  name        = "${local.prefix}-backup-vault"
  kms_key_arn = aws_kms_key.main.arn
  tags        = { Name = "${local.prefix}-backup-vault" }
}

resource "aws_backup_plan" "daily" {
  name = "${local.prefix}-backup-plan"

  rule {
    rule_name         = "daily-db"
    target_vault_name = aws_backup_vault.main.name
    schedule          = "cron(0 1 * * ? *)"

    lifecycle {
      cold_storage_after = 30
      delete_after       = 365
    }

    copy_action {
      destination_vault_arn = aws_backup_vault.main.arn
      lifecycle {
        delete_after = 90
      }
    }
  }

  tags = { Name = "${local.prefix}-backup-plan" }
}

resource "aws_backup_selection" "aurora" {
  iam_role_arn = aws_iam_role.backup.arn
  name         = "${local.prefix}-db-selection"
  plan_id      = aws_backup_plan.daily.id

  resources = [aws_db_instance.main.arn]
}
