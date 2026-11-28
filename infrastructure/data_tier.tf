# ─── Aurora PostgreSQL Cluster ────────────────────────────────────────────────
resource "aws_db_subnet_group" "aurora" {
  name       = "${local.prefix}-aurora-subnet-group"
  subnet_ids = aws_subnet.isolated[*].id
  tags       = { Name = "${local.prefix}-aurora-subnet-group" }
}

resource "random_password" "db" {
  length  = 32
  special = false
}

resource "aws_rds_cluster" "aurora" {
  cluster_identifier     = "${local.prefix}-aurora"
  engine                 = "aurora-postgresql"
  engine_version         = "15.4"
  database_name          = var.db_name
  master_username        = var.db_username
  master_password        = random_password.db.result
  db_subnet_group_name   = aws_db_subnet_group.aurora.name
  vpc_security_group_ids = [aws_security_group.aurora.id]

  storage_encrypted = true
  kms_key_id        = aws_kms_key.main.arn

  backup_retention_period      = 14
  preferred_backup_window      = "02:00-03:00"
  preferred_maintenance_window = "sun:04:00-sun:05:00"
  deletion_protection          = true
  skip_final_snapshot          = false
  final_snapshot_identifier    = "${local.prefix}-aurora-final"

  enabled_cloudwatch_logs_exports = ["postgresql"]
  copy_tags_to_snapshot           = true

  # Enable Performance Insights
  tags = { Name = "${local.prefix}-aurora" }
}

# Writer instance (AZ a)
resource "aws_rds_cluster_instance" "writer" {
  identifier         = "${local.prefix}-aurora-writer"
  cluster_identifier = aws_rds_cluster.aurora.id
  instance_class     = var.db_instance_class
  engine             = aws_rds_cluster.aurora.engine
  engine_version     = aws_rds_cluster.aurora.engine_version

  publicly_accessible        = false
  auto_minor_version_upgrade = true
  availability_zone          = local.azs[0]

  performance_insights_enabled          = true
  performance_insights_kms_key_id       = aws_kms_key.main.arn
  performance_insights_retention_period = 7

  monitoring_interval = 60
  monitoring_role_arn = aws_iam_role.rds_monitoring.arn

  tags = { Name = "${local.prefix}-aurora-writer", Role = "writer" }
}

# Readers (AZ b, c) — up to 15 total via auto scaling
resource "aws_rds_cluster_instance" "readers" {
  count              = 2
  identifier         = "${local.prefix}-aurora-reader-${count.index + 1}"
  cluster_identifier = aws_rds_cluster.aurora.id
  instance_class     = var.db_instance_class
  engine             = aws_rds_cluster.aurora.engine
  engine_version     = aws_rds_cluster.aurora.engine_version

  publicly_accessible        = false
  auto_minor_version_upgrade = true
  availability_zone          = local.azs[count.index + 1]

  performance_insights_enabled          = true
  performance_insights_kms_key_id       = aws_kms_key.main.arn
  performance_insights_retention_period = 7

  monitoring_interval = 60
  monitoring_role_arn = aws_iam_role.rds_monitoring.arn

  tags = { Name = "${local.prefix}-aurora-reader-${count.index + 1}", Role = "reader" }

  depends_on = [aws_rds_cluster_instance.writer]
}

# Aurora Auto Scaling (reader auto scaling up to 15)
resource "aws_appautoscaling_target" "aurora_readers" {
  max_capacity       = 13  # 2 base + 13 auto = 15 max
  min_capacity       = 0
  resource_id        = "cluster:${aws_rds_cluster.aurora.cluster_identifier}"
  scalable_dimension = "rds:cluster:ReadReplicaCount"
  service_namespace  = "rds"

  depends_on = [aws_rds_cluster_instance.readers]
}

resource "aws_appautoscaling_policy" "aurora_readers_cpu" {
  name               = "${local.prefix}-aurora-reader-cpu"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.aurora_readers.resource_id
  scalable_dimension = aws_appautoscaling_target.aurora_readers.scalable_dimension
  service_namespace  = aws_appautoscaling_target.aurora_readers.service_namespace

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "RDSReaderAverageCPUUtilization"
    }
    target_value       = 70.0
    scale_in_cooldown  = 300
    scale_out_cooldown = 60
  }
}

# ─── RDS Proxy ────────────────────────────────────────────────────────────────
resource "aws_db_proxy" "main" {
  name                   = "${local.prefix}-rds-proxy"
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

  tags = { Name = "${local.prefix}-rds-proxy" }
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
  db_cluster_identifier = aws_rds_cluster.aurora.cluster_identifier
  db_proxy_name         = aws_db_proxy.main.name
  target_group_name     = aws_db_proxy_default_target_group.main.name
}

# ─── ElastiCache Redis (Cluster Mode) ─────────────────────────────────────────
resource "aws_elasticache_subnet_group" "redis" {
  name       = "${local.prefix}-redis-subnet-group"
  subnet_ids = aws_subnet.isolated[*].id
  tags       = { Name = "${local.prefix}-redis-subnet-group" }
}

resource "aws_elasticache_replication_group" "redis" {
  replication_group_id = "${local.prefix}-redis"
  description          = "Enterprise Redis cluster with auto-scaled shards"

  node_type            = var.redis_node_type
  num_node_groups      = var.redis_num_shards        # shards
  replicas_per_node_group = var.redis_replicas       # read replicas per shard

  port                 = 6379
  parameter_group_name = aws_elasticache_parameter_group.redis.name
  subnet_group_name    = aws_elasticache_subnet_group.redis.name
  security_group_ids   = [aws_security_group.redis.id]

  at_rest_encryption_enabled = true
  transit_encryption_enabled = true
  kms_key_id                 = aws_kms_key.main.arn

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
    rule_name         = "daily-aurora"
    target_vault_name = aws_backup_vault.main.name
    schedule          = "cron(0 1 * * ? *)"  # Daily at 01:00 UTC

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
  name         = "${local.prefix}-aurora-selection"
  plan_id      = aws_backup_plan.daily.id

  resources = [aws_rds_cluster.aurora.arn]
}
