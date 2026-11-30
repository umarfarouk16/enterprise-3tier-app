# ─── ALB (public) ─────────────────────────────────────────────────────────────
resource "aws_security_group" "alb_public" {
  name        = "${local.prefix}-sg-public-alb"
  description = "Public ALB: HTTPS/HTTP ingress from internet"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTPS from internet"
  }
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTP redirect"
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = "${local.prefix}-sg-alb-public", Tier = "web" }
}

# ─── Web tier (EC2) ───────────────────────────────────────────────────────────
resource "aws_security_group" "web" {
  name        = "${local.prefix}-sg-web"
  description = "Web EC2: inbound from public ALB only"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port                = 80
    to_port                  = 80
    protocol                 = "tcp"
    security_groups          = [aws_security_group.alb_public.id]
    description              = "HTTP from public ALB"
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = "${local.prefix}-sg-web", Tier = "web" }
}

# ─── Internal ALB ─────────────────────────────────────────────────────────────
resource "aws_security_group" "alb_internal" {
  name        = "${local.prefix}-sg-internal-alb"
  description = "Internal ALB: inbound from web tier only"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port                = 3001
    to_port                  = 3001
    protocol                 = "tcp"
    security_groups          = [aws_security_group.web.id]
    description              = "API from web tier"
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = "${local.prefix}-sg-internal-alb", Tier = "app" }
}

# ─── App tier (EC2) ───────────────────────────────────────────────────────────
resource "aws_security_group" "app" {
  name        = "${local.prefix}-sg-app"
  description = "App EC2: inbound from internal ALB only"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port                = 3001
    to_port                  = 3001
    protocol                 = "tcp"
    security_groups          = [aws_security_group.alb_internal.id]
    description              = "API port from internal ALB"
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = "${local.prefix}-sg-app", Tier = "app" }
}

# ─── RDS PostgreSQL ───────────────────────────────────────────────────────────
resource "aws_security_group" "aurora" {
  name        = "${local.prefix}-sg-aurora"
  description = "Aurora: inbound from RDS Proxy only"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port                = 5432
    to_port                  = 5432
    protocol                 = "tcp"
    security_groups          = [aws_security_group.rds_proxy.id]
    description              = "PostgreSQL from RDS Proxy"
  }
  ingress {
    from_port                = 5432
    to_port                  = 5432
    protocol                 = "tcp"
    security_groups          = [aws_security_group.app.id]
    description              = "PostgreSQL from app tier (direct)"
  }
  tags = { Name = "${local.prefix}-sg-aurora", Tier = "data" }
}

# ─── RDS Proxy ────────────────────────────────────────────────────────────────
resource "aws_security_group" "rds_proxy" {
  name        = "${local.prefix}-sg-rds-proxy"
  description = "RDS Proxy: inbound from app tier only"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port                = 5432
    to_port                  = 5432
    protocol                 = "tcp"
    security_groups          = [aws_security_group.app.id]
    description              = "PostgreSQL from app tier"
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = "${local.prefix}-sg-rds-proxy", Tier = "data" }
}

# ─── ElastiCache Redis ────────────────────────────────────────────────────────
resource "aws_security_group" "redis" {
  name        = "${local.prefix}-sg-redis"
  description = "ElastiCache Redis: inbound from app tier only"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port                = 6379
    to_port                  = 6379
    protocol                 = "tcp"
    security_groups          = [aws_security_group.app.id]
    description              = "Redis from app tier"
  }
  tags = { Name = "${local.prefix}-sg-redis", Tier = "data" }
}
