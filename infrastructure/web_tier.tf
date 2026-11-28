# ─── Public Application Load Balancer ────────────────────────────────────────
resource "aws_lb" "public" {
  name               = "${local.prefix}-alb-public"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb_public.id]
  subnets            = aws_subnet.public[*].id

  enable_deletion_protection = true
  enable_http2               = true
  drop_invalid_header_fields = true

  access_logs {
    bucket  = aws_s3_bucket.alb_logs.id
    prefix  = "public-alb"
    enabled = true
  }

  tags = { Name = "${local.prefix}-alb-public" }
}

# HTTP listener
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.public.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}

resource "aws_lb_target_group" "web" {
  name             = "${local.prefix}-tg-web"
  port             = 80
  protocol         = "HTTP"
  vpc_id           = aws_vpc.main.id
  target_type      = "instance"

  health_check {
    path                = "/health.html"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
  }

  tags = { Name = "${local.prefix}-tg-web" }
}

# ─── Web Tier Launch Template ─────────────────────────────────────────────────
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }
}

resource "aws_launch_template" "web" {
  name_prefix   = "${local.prefix}-lt-web-"
  image_id      = data.aws_ami.amazon_linux.id
  instance_type = var.web_instance_type

  iam_instance_profile { arn = aws_iam_instance_profile.web.arn }
  vpc_security_group_ids = [aws_security_group.web.id]

  metadata_options {
    http_tokens                 = "required"  # IMDSv2
    http_put_response_hop_limit = 1
  }

  monitoring { enabled = true }

  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_size           = 20
      volume_type           = "gp3"
      encrypted             = true
      kms_key_id            = aws_kms_key.main.arn
      delete_on_termination = true
    }
  }

  user_data = base64encode(<<-EOF
    #!/bin/bash
    yum update -y
    yum install -y nginx aws-cli

    # Install Node.js for health check endpoint served from nginx
    # The actual frontend static files would be deployed via CodeDeploy/S3
    cat > /usr/share/nginx/html/health.html << 'HTML'
    <html><body>OK</body></html>
    HTML

    # Configure nginx as reverse proxy to internal ALB
    cat > /etc/nginx/conf.d/app.conf << 'NGINX'
    server {
      listen 80;
      server_name _;

      location /health.html {
        root /usr/share/nginx/html;
        access_log off;
      }

      location /api/ {
        proxy_pass http://${aws_lb.internal.dns_name}:3001;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
      }

      location / {
        root /var/www/frontend;
        try_files $uri $uri/ /index.html;
      }
    }
    NGINX

    mkdir -p /var/www/frontend

    # Pull latest frontend build from S3
    aws s3 cp s3://${aws_s3_bucket.artifacts.bucket}/frontend.tar.gz /tmp/ && \
      tar -xzf /tmp/frontend.tar.gz -C /var/www/frontend || \
      echo "No frontend artifact yet — nginx will serve health check only"

    systemctl enable nginx
    systemctl start nginx

    # Tag with AZ info for health reporting
    INSTANCE_ID=$(curl -s http://169.254.169.254/latest/meta-data/instance-id)
    AZ=$(curl -s http://169.254.169.254/latest/meta-data/placement/availability-zone)
    aws ec2 create-tags --resources $INSTANCE_ID --tags Key=AZ,Value=$AZ --region ${var.aws_region}
  EOF
  )

  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${local.prefix}-web", Tier = "web" }
  }

  lifecycle { create_before_destroy = true }
}

# ─── Web Auto Scaling Group ───────────────────────────────────────────────────
resource "aws_autoscaling_group" "web" {
  name             = "${local.prefix}-asg-web"
  min_size         = var.web_min_size
  max_size         = var.web_max_size
  desired_capacity = var.web_min_size
  vpc_zone_identifier = aws_subnet.public[*].id

  launch_template {
    id      = aws_launch_template.web.id
    version = "$Latest"
  }

  target_group_arns         = [aws_lb_target_group.web.arn]
  health_check_type         = "ELB"
  health_check_grace_period = 120

  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 90
      instance_warmup        = 120
    }
  }

  tag {
    key                 = "Name"
    value               = "${local.prefix}-web"
    propagate_at_launch = true
  }

  lifecycle { create_before_destroy = true }
}

# Target tracking — CPU 60%
resource "aws_autoscaling_policy" "web_cpu" {
  name                   = "${local.prefix}-asg-web-cpu"
  autoscaling_group_name = aws_autoscaling_group.web.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = var.asg_cpu_target
  }
}

# Request count per target
resource "aws_autoscaling_policy" "web_requests" {
  name                   = "${local.prefix}-asg-web-requests"
  autoscaling_group_name = aws_autoscaling_group.web.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ALBRequestCountPerTarget"
      resource_label         = "${aws_lb.public.arn_suffix}/${aws_lb_target_group.web.arn_suffix}"
    }
    target_value = 1000
  }
}

# S3 bucket for ALB access logs
resource "aws_s3_bucket" "alb_logs" {
  bucket        = "${local.prefix}-alb-logs-${data.aws_caller_identity.current.account_id}"
  force_destroy = false
  tags          = { Name = "${local.prefix}-alb-logs" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "alb_logs" {
  bucket = aws_s3_bucket.alb_logs.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.main.arn
    }
  }
}

resource "aws_s3_bucket_public_access_block" "alb_logs" {
  bucket                  = aws_s3_bucket.alb_logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ─── Artifacts S3 Bucket ──────────────────────────────────────────────────────
resource "aws_s3_bucket" "artifacts" {
  bucket        = "${local.prefix}-artifacts-${data.aws_caller_identity.current.account_id}"
  force_destroy = false
  tags          = { Name = "${local.prefix}-artifacts" }
}

resource "aws_s3_bucket_versioning" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  versioning_configuration { status = "Enabled" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.main.arn
    }
  }
}

resource "aws_s3_bucket_public_access_block" "artifacts" {
  bucket                  = aws_s3_bucket.artifacts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

data "aws_caller_identity" "current" {}
data "aws_elb_service_account" "main" {}

resource "aws_s3_bucket_policy" "alb_logs" {
  bucket = aws_s3_bucket.alb_logs.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = data.aws_elb_service_account.main.arn }
      Action    = "s3:PutObject"
      Resource  = "${aws_s3_bucket.alb_logs.arn}/public-alb/AWSLogs/${data.aws_caller_identity.current.account_id}/*"
    }]
  })
}
