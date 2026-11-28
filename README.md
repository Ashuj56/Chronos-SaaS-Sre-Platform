# Chronos — Resilient Time-Tracking SaaS API & SRE Platform

A production-style, multi-tenant REST API built to demonstrate **Site Reliability & Platform Engineering** competencies: Infrastructure-as-Code, CI/CD automation, container orchestration, observability, load testing, and incident post-mortems.

---

## Quick Start (Phase 0 — Local Dev)

**Prerequisites:** Docker Desktop, Node.js ≥ 20, npm

```bash
# 1. Clone & enter the repo
git clone <your-repo-url>
cd <repo>

# 2. Start the full local stack (PostgreSQL + Prometheus + Grafana)
docker compose up postgres prometheus grafana -d

# 3. Install API dependencies
cd app
npm install

# 4. Copy env config
cp .env.example .env

# 5. Run the API in hot-reload dev mode
npm run dev
```

| Service    | URL                           | Credentials      |
| :--------- | :---------------------------- | :--------------- |
| **API**    | http://localhost:3000         | —                |
| **Grafana**| http://localhost:3001         | admin / admin    |
| **Prometheus** | http://localhost:9090     | —                |
| **PostgreSQL** | localhost:5432            | saasuser/saaspass|

---

## API Endpoints

All business routes require the `x-tenant-id: <uuid>` header.

| Method | Path | Description |
| :----- | :--- | :---------- |
| `GET` | `/healthz` | Liveness probe — event loop alive? |
| `GET` | `/readyz` | Readiness probe — DB reachable? |
| `GET` | `/metrics` | Prometheus RED metrics |
| `GET` | `/api/v1/projects` | List projects for tenant |
| `POST` | `/api/v1/projects` | Create a project |
| `GET` | `/api/v1/projects/:id` | Get a single project |
| `DELETE` | `/api/v1/projects/:id` | Delete a project |
| `GET` | `/api/v1/time-entries` | List time entries (`?project_id=`) |
| `POST` | `/api/v1/time-entries` | Log a time entry |
| `DELETE` | `/api/v1/time-entries/:id` | Delete a time entry |

---

## Running Tests

```bash
cd app

# Start DB first
docker compose up postgres -d

# Run all tests (unit + integration)
npm test

# With coverage report
npm run test:coverage
```

---

## Linting & Formatting

```bash
cd app
npm run lint          # ESLint
npm run format:check  # Prettier check
npm run format        # Prettier fix
```

---

## SRE Reliability Patterns Implemented

| Pattern | Implementation |
| :--- | :--- |
| **Liveness / Readiness Probes** | `/healthz` (fast) and `/readyz` (checks DB) |
| **Graceful Shutdown** | Traps `SIGTERM`/`SIGINT`, drains requests, closes pool |
| **Structured JSON Logging** | `pino` with `request_id`, `tenant_id`, `duration_ms` |
| **Connection Pool Tuning** | Explicit `max`, `idleTimeoutMillis`, `connectionTimeoutMillis` |
| **Exponential Backoff + Jitter** | `withRetry()` for transient DB errors |
| **RED Metrics** | Prometheus counters & histograms on every route |
| **Non-root Container** | Dockerfile runs as `appuser` |
| **Multi-stage Docker Build** | Minimal production image — no devDeps, no source |
| **Tenant Isolation** | All queries scoped to `tenant_id` from header |

---

## Project Phases

| Phase | Status | Description |
| :---- | :----- | :---------- |
| 0 | ✅ Done | Repo setup, docker-compose, linting |
| 1 | ✅ Done | Resilient SaaS API with all SRE patterns |
| 2 | ✅ Done | Kubernetes manifests + Kustomize overlays + kind setup script |
| 3 | ✅ Done | Terraform AWS infrastructure (VPC, EKS, RDS, ECR, ALB, OIDC) |
| 4 | ✅ Done | GitHub Actions CI/CD + Python SRE CLI |
| 5 | ✅ Ready | Observability (`helm-values.yaml`, Grafana dashboard), Locust load tests, capacity report |
| 6 | ✅ Ready | Chaos experiment + blameless post-mortem (`docs/postmortems/001-db-pool-exhaustion.md`) |
