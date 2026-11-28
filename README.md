# Enterprise 3-Tier App on AWS

React + Node.js + PostgreSQL application deployed on a production-grade AWS 3-tier architecture, fully defined with Terraform.

## Architecture

```
Users → Public ALB (HTTP)
              ↓
   Web EC2 ASG (3 AZs, min 3, CPU 60%)
         nginx + React SPA
              ↓
        Internal ALB
              ↓
   App EC2 ASG (3 AZs, min 3, CPU 60%)
         Node.js Express API
            ↙         ↘
       RDS Proxy    ElastiCache Redis
           ↓          (2 shards, 1 replica each)
    Aurora PostgreSQL
    Writer AZ-a + Readers AZ-b, AZ-c
```

> CloudFront, WAF, and Route 53 are not included — to be added once a domain is available.

## Quick Start (Local)

```bash
docker compose up --build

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
│   │   ├── middleware/     # JWT auth, requireRole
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

### Deploy

```bash
cd infrastructure
terraform init
terraform plan
terraform apply
```

Or use the helper script:

```bash
bash scripts/deploy-infra.sh
```

### What gets created

| Resource | Details |
|---|---|
| VPC | 3 AZs, public / private / isolated subnets |
| Public ALB | Multi-AZ, HTTP |
| Web ASG | min 3, max 12, CPU 60% target, instance refresh |
| Internal ALB | Private, app tier only |
| App ASG | min 3, max 12, CPU 60% + request count targets |
| Aurora PostgreSQL | v15, writer + 2 readers, auto-scales to 15 ACUs |
| RDS Proxy | Connection pooling, IAM auth, TLS |
| ElastiCache Redis | v7, 2 shards + 1 replica each |
| KMS | Single CMK for all tiers, auto-rotation |
| Secrets Manager | DB password + JWT secret, 30-day rotation |
| CloudWatch | Alarms (CPU, latency, 5xx, connections), dashboard |
| AWS Backup | Daily Aurora snapshots, 365-day retention |
| VPC Flow Logs | All traffic logged to CloudWatch |

## CI/CD

Two GitHub Actions workflows handle all deployments automatically.

### Workflows

| Workflow | Trigger | What it does |
|---|---|---|
| `deploy-app.yml` | Push to `main` touching `frontend/` or `backend/` | Builds, uploads to S3, triggers rolling ASG refresh |
| `deploy-infra.yml` | Push/PR to `main` touching `infrastructure/` | `terraform plan` on PR, `terraform apply` on merge |

### Application deployment flow

```
Push to main
     │
     ├── frontend/** ──► npm run build ──► frontend.tar.gz ──► S3
     │
     └── backend/**  ──► npm ci        ──► backend.tar.gz  ──► S3
                                                                 │
                                              ASG instance refresh
                                         (new EC2s pull from S3 on boot)
```

New instances boot, pull the latest artifact from S3, and join the load balancer. Old instances are drained and terminated. At least 90% of instances stay healthy throughout.

### Setup

**1. Add GitHub secrets** (repo → Settings → Secrets → Actions):

| Secret | Value |
|---|---|
| `AWS_ACCESS_KEY_ID` | IAM user access key |
| `AWS_SECRET_ACCESS_KEY` | IAM user secret key |

The IAM user needs permissions to: `s3:PutObject` on the artifacts bucket, `autoscaling:StartInstanceRefresh`, and full Terraform permissions for the infra workflow.

**2. Deploy infrastructure first** (once, manually):

```bash
cd infrastructure
terraform init
terraform apply
```

This creates all AWS resources including the S3 artifacts bucket. After this, all future changes deploy automatically via GitHub Actions.

**3. Push to deploy** — every push to `main` that touches `frontend/` or `backend/` triggers a full build and rolling deploy.

## Security Highlights

- **IMDSv2 required** on all EC2 instances
- **Security groups** — each tier only accepts traffic from the tier directly above it
- **KMS encryption** at rest — EBS, Aurora, Redis, S3, Secrets Manager
- **TLS in transit** — RDS Proxy (TLS required), Redis in-transit encryption
- **IAM least privilege** — per-tier roles scoped to specific Secrets Manager ARNs
- **VPC Flow Logs** — all traffic captured for security analysis

## Application Features

- JWT authentication with Redis-backed token blacklist
- Product catalog with Redis caching (60s TTL)
- Order management with stock validation
- Dashboard KPIs with 2-minute Redis cache
- Role-based access: `admin` / `manager` / `viewer`
- `/health` endpoint for ALB health checks (checks DB + Redis)
- Graceful shutdown on SIGTERM / SIGINT
