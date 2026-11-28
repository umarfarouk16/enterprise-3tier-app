# Enterprise 3-Tier App on AWS

React + Node.js + PostgreSQL application matching the enterprise AWS architecture.

## Architecture

```
Users → Route 53 → CloudFront + WAF → Public ALB
                                           ↓
                              Web EC2 ASG (3 AZs, min 3, CPU 60%)
                                      nginx + React SPA
                                           ↓
                                    Internal ALB
                                           ↓
                              App EC2 ASG (3 AZs, min 3, CPU 60%)
                               Node.js Express API
                                     ↙       ↘
                              RDS Proxy    ElastiCache Redis
                                  ↓         (auto-sharded)
                           Aurora PostgreSQL
                           Writer AZ-a + Readers AZ-b,c
```

## Quick Start (Local)

```bash
# Start all services with Docker Compose
docker compose up --build

# App available at:
# Frontend: http://localhost:3000
# Backend:  http://localhost:3001
# Login:    alice@enterprise.com / any password
```

## Project Structure

```
enterprise-3tier-app/
├── frontend/               # React + Vite + Tailwind (Web tier)
│   ├── src/
│   │   ├── pages/          # Dashboard, Products, Orders, Users, SystemHealth
│   │   ├── components/     # Sidebar, StatCard
│   │   ├── hooks/          # useAuth (JWT + React Context)
│   │   └── utils/          # Axios API client
│   ├── Dockerfile          # nginx multi-stage build
│   └── nginx.conf          # Reverse proxy + SPA fallback + security headers
│
├── backend/                # Node.js Express (App tier)
│   ├── src/
│   │   ├── index.js        # Express app + graceful shutdown
│   │   ├── models/         # Sequelize: User, Product, Order, OrderItem
│   │   ├── routes/         # auth, products, orders, metrics, users, health
│   │   ├── middleware/      # JWT auth, requireRole
│   │   └── config/         # DB (Aurora), Redis, Winston logger
│   └── Dockerfile
│
├── infrastructure/         # Terraform (IaC)
│   ├── main.tf             # Provider, locals
│   ├── variables.tf        # All input variables
│   ├── vpc.tf              # VPC, 3-tier subnets, NAT GWs, flow logs
│   ├── security_groups.tf  # Per-tier SGs (least privilege)
│   ├── web_tier.tf         # Public ALB, Web ASG, Launch Template
│   ├── app_tier.tf         # Internal ALB, App ASG, Launch Template
│   ├── data_tier.tf        # Aurora, RDS Proxy, ElastiCache Redis, Backup
│   ├── edge.tf             # WAF, CloudFront, Route 53
│   ├── iam.tf              # Per-tier IAM roles (least privilege)
│   ├── kms_secrets.tf      # KMS key, Secrets Manager + rotation
│   ├── monitoring.tf       # CloudWatch alarms, dashboard, SNS
│   └── outputs.tf
│
├── docker-compose.yml      # Local dev (Postgres + Redis + backend + frontend)
└── scripts/deploy-infra.sh
```

## AWS Deploy

### Prerequisites
- AWS CLI configured with appropriate permissions
- Terraform >= 1.6
- ACM certificate in us-east-1 (for CloudFront)
- Route 53 hosted zone (optional)

### Deploy

```bash
export AWS_REGION=us-east-1
export DOMAIN_NAME=yourdomain.com           # optional
export ACM_CERTIFICATE_ARN=arn:aws:acm:...  # optional

bash scripts/deploy-infra.sh
```

### What gets created

| Resource | Details |
|----------|---------|
| VPC | 3 AZs, public/private/isolated subnets |
| Public ALB | Multi-AZ, TLS, WAF-attached |
| Web ASG | min 3, CPU 60% target, instance refresh |
| Internal ALB | Private only, app tier |
| App ASG | min 3, CPU 60% + request count targets |
| Aurora | PostgreSQL 15, writer + 2 readers, auto-scales to 15 |
| RDS Proxy | Connection pooling, IAM auth, TLS |
| ElastiCache | Redis 7, 2 shards + 1 replica each |
| CloudFront | CDN + WAF (CRS, SQLi, bad inputs, rate limit) |
| Route 53 | A record → CloudFront + health check |
| KMS | Single key for all tiers, auto-rotation |
| Secrets Manager | DB password + JWT secret, 30-day rotation |
| CloudWatch | Alarms (CPU, latency, 5xx, connections), dashboard |
| AWS Backup | Daily Aurora snapshots, 365-day retention |
| VPC Flow Logs | All traffic logged to CloudWatch |

## Security Highlights

- **IMDSv2 required** on all EC2 instances
- **Security groups**: each tier only accepts traffic from the tier above
- **KMS encryption** at rest: EBS, Aurora, Redis, S3, Secrets Manager
- **TLS in transit**: ALB → EC2, RDS Proxy (TLS required), Redis (TLS)
- **WAF**: AWS Managed Rules (CRS + SQLi + KnownBadInputs) + rate limiting
- **IAM least privilege**: per-tier roles, Secrets Manager access scoped to specific ARNs
- **VPC Flow Logs**: all traffic captured for security analysis

## Application Features

- JWT authentication with Redis-backed token blacklist
- Product catalog with Redis caching (60s TTL)
- Order management with stock validation
- Dashboard KPIs with 2-minute Redis cache (reduces Aurora load)
- Role-based access: admin / manager / viewer
- `/health` endpoint for ALB health checks (checks DB + Redis)
- Graceful shutdown (SIGTERM/SIGINT)
