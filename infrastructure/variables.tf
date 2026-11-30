variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Project name used for resource naming"
  type        = string
  default     = "enterprise"
}

variable "environment" {
  description = "Environment name (prod, staging)"
  type        = string
  default     = "prod"
}

# VPC
variable "vpc_cidr" {
  description = "VPC CIDR block"
  type        = string
  default     = "10.0.0.0/16"
}

# EC2
variable "web_instance_type" {
  description = "EC2 instance type for web tier"
  type        = string
  default     = "t3.small"
}

variable "app_instance_type" {
  description = "EC2 instance type for app tier"
  type        = string
  default     = "t3.small"
}

variable "web_min_size" {
  type    = number
  default = 3
}
variable "web_max_size" {
  type    = number
  default = 12
}
variable "app_min_size" {
  type    = number
  default = 3
}
variable "app_max_size" {
  type    = number
  default = 12
}
variable "asg_cpu_target" {
  type    = number
  default = 60
}

# Database
variable "db_instance_class" {
  description = "Aurora instance class"
  type        = string
  default     = "db.t3.micro"
}

variable "db_name" {
  type    = string
  default = "enterprise_db"
}
variable "db_username" {
  type    = string
  default = "dbadmin"
}

# Cache
variable "redis_node_type" {
  description = "ElastiCache Redis node type"
  type        = string
  default     = "cache.r6g.large"
}

variable "redis_num_shards" {
  type    = number
  default = 2
}
variable "redis_replicas" {
  type    = number
  default = 1
}

variable "domain_name" {
  description = "Root domain name for Route 53 and CloudFront"
  type        = string
  default     = "umarfkporfolio.website"
}
