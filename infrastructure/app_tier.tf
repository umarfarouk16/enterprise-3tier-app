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
  name_prefix  = "app-"
  port         = 3001
  protocol     = "HTTP"
  vpc_id       = aws_vpc.main.id
  target_type  = "instance"

  health_check {
    path                = "/health"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
    matcher             = "200-299"
  }

  stickiness {
    type    = "lb_cookie"
    enabled = false
  }

  tags = { Name = "${local.prefix}-tg-app" }

  lifecycle { create_before_destroy = true }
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
      delete_on_termination = true
    }
  }

  user_data = base64encode(<<-EOF
    #!/bin/bash
    set -euo pipefail
    yum install -y aws-cli
    aws s3 cp s3://${aws_s3_bucket.artifacts.bucket}/setup-backend-full.sh /tmp/setup-backend-full.sh
    bash /tmp/setup-backend-full.sh >> /var/log/app-setup.log 2>&1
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
