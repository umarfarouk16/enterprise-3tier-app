# ─── Internal Application Load Balancer ──────────────────────────────────────
resource "aws_lb" "internal" {
  name               = "${local.prefix}-alb-internal"
  internal           = true
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb_internal.id]
  subnets            = aws_subnet.private[*].id

  enable_deletion_protection = true
  enable_http2               = true
  drop_invalid_header_fields = true

  tags = { Name = "${local.prefix}-alb-internal" }
}

resource "aws_lb_listener" "internal_api" {
  load_balancer_arn = aws_lb.internal.arn
  port              = 3001
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}

resource "aws_lb_target_group" "app" {
  name        = "${local.prefix}-tg-app"
  port        = 3001
  protocol    = "HTTP"
  vpc_id      = aws_vpc.main.id
  target_type = "instance"

  health_check {
    path                = "/health"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
    matcher             = "200,207"
  }

  stickiness {
    type    = "lb_cookie"
    enabled = false
  }

  tags = { Name = "${local.prefix}-tg-app" }
}

# ─── App Tier Launch Template ─────────────────────────────────────────────────
resource "aws_launch_template" "app" {
  name_prefix   = "${local.prefix}-lt-app-"
  image_id      = data.aws_ami.amazon_linux.id
  instance_type = var.app_instance_type

  iam_instance_profile { arn = aws_iam_instance_profile.app.arn }
  vpc_security_group_ids = [aws_security_group.app.id]

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  monitoring { enabled = true }

  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_size           = 30
      volume_type           = "gp3"
      encrypted             = true
      kms_key_id            = aws_kms_key.main.arn
      delete_on_termination = true
    }
  }

  user_data = base64encode(<<-EOF
    #!/bin/bash
    yum update -y
    yum install -y aws-cli

    # Install Node.js 20
    curl -fsSL https://rpm.nodesource.com/setup_20.x | bash -
    yum install -y nodejs

    # Fetch DB password from Secrets Manager
    DB_SECRET=$(aws secretsmanager get-secret-value \
      --secret-id ${aws_secretsmanager_secret.db_password.arn} \
      --region ${var.aws_region} \
      --query SecretString --output text)

    DB_PASSWORD=$(echo $DB_SECRET | python3 -c "import sys,json; print(json.load(sys.stdin)['password'])")
    JWT_SECRET=$(aws secretsmanager get-secret-value \
      --secret-id ${aws_secretsmanager_secret.jwt_secret.arn} \
      --region ${var.aws_region} \
      --query SecretString --output text)

    INSTANCE_ID=$(curl -s http://169.254.169.254/latest/meta-data/instance-id)
    AZ=$(curl -s http://169.254.169.254/latest/meta-data/placement/availability-zone)

    # Write app environment
    cat > /opt/app/.env << ENV
    NODE_ENV=production
    PORT=3001
    DB_HOST=${aws_db_instance.main.address}
    DB_PORT=5432
    DB_NAME=${var.db_name}
    DB_USER=${var.db_username}
    DB_PASSWORD=$DB_PASSWORD
    DB_POOL_MAX=10
    REDIS_HOST=${aws_elasticache_replication_group.redis.configuration_endpoint_address}
    REDIS_PORT=6379
    REDIS_CLUSTER_MODE=true
    JWT_SECRET=$JWT_SECRET
    CORS_ORIGIN=http://${aws_lb.public.dns_name}
    AWS_REGION=${var.aws_region}
    INSTANCE_ID=$INSTANCE_ID
    AWS_AZ=$AZ
    TIER=app
    LOG_LEVEL=info
    ENV

    # Pull app code from S3 (deployed via CI/CD)
    mkdir -p /opt/app
    aws s3 cp s3://${aws_s3_bucket.artifacts.bucket}/backend.tar.gz /tmp/ && \
      tar -xzf /tmp/backend.tar.gz -C /opt/app || \
      echo "No backend artifact yet"

    # Install dependencies and start
    cd /opt/app
    npm install --production

    # Set up systemd service
    cat > /etc/systemd/system/enterprise-api.service << SERVICE
    [Unit]
    Description=Enterprise API
    After=network.target

    [Service]
    Type=simple
    User=ec2-user
    WorkingDirectory=/opt/app
    EnvironmentFile=/opt/app/.env
    ExecStart=/usr/bin/node src/index.js
    Restart=always
    RestartSec=5

    [Install]
    WantedBy=multi-user.target
    SERVICE

    systemctl daemon-reload
    systemctl enable enterprise-api
    systemctl start enterprise-api
  EOF
  )

  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${local.prefix}-app", Tier = "app" }
  }

  lifecycle { create_before_destroy = true }
}

# ─── App Auto Scaling Group ───────────────────────────────────────────────────
resource "aws_autoscaling_group" "app" {
  name             = "${local.prefix}-asg-app"
  min_size         = var.app_min_size
  max_size         = var.app_max_size
  desired_capacity = var.app_min_size
  vpc_zone_identifier = aws_subnet.private[*].id

  launch_template {
    id      = aws_launch_template.app.id
    version = "$Latest"
  }

  target_group_arns         = [aws_lb_target_group.app.arn]
  health_check_type         = "ELB"
  health_check_grace_period = 180

  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 90
      instance_warmup        = 180
    }
  }

  tag {
    key                 = "Name"
    value               = "${local.prefix}-app"
    propagate_at_launch = true
  }

  lifecycle { create_before_destroy = true }
}

# Target tracking — CPU 60%
resource "aws_autoscaling_policy" "app_cpu" {
  name                   = "${local.prefix}-asg-app-cpu"
  autoscaling_group_name = aws_autoscaling_group.app.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = var.asg_cpu_target
  }
}

# Request count scaling
resource "aws_autoscaling_policy" "app_requests" {
  name                   = "${local.prefix}-asg-app-requests"
  autoscaling_group_name = aws_autoscaling_group.app.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ALBRequestCountPerTarget"
      resource_label         = "${aws_lb.internal.arn_suffix}/${aws_lb_target_group.app.arn_suffix}"
    }
    target_value = 500
  }
}
