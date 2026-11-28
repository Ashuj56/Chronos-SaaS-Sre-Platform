# Post-Mortem 001: Database Connection Pool Exhaustion Under Load

- **Date:** _YYYY-MM-DD_
- **Authors:** _Your Name_
- **Status:** Resolved (Chaos Experiment / Simulation)
- **Severity:** SEV-2 (Partial API degradation, elevated 5xx & p95 latency)

---

## 1. Executive Summary
During a scheduled load test / chaos experiment on the `dev` EKS cluster, a misconfigured `DB_POOL_MAX=2` setting combined with a simulated slow query caused the PostgreSQL connection pool to exhaust under moderate traffic (100 concurrent users). The `HighP95Latency` and `HighErrorRate` Prometheus alerts fired within 2 minutes. On-call triage using `sre_cli.py triage` and Grafana isolated the bottleneck, and rolling back `DB_POOL_MAX` to `10` restored full service health.

---

## 2. Customer Impact
- **Duration:** ~8 minutes of degraded performance.
- **Symptoms:** `POST /api/v1/projects` and `GET /api/v1/time-entries` experienced `500` / `503` errors and p95 latency spikes > 5s.
- **Readiness Probes:** `/readyz` returned `503` on saturated pods, preventing the ALB from routing new requests to affected instances.

---

## 3. Timeline (UTC)

| Time (UTC) | Event |
| :--- | :--- |
| `T+00:00` | Chaos injected: `kubectl set env deployment/saas-api DB_POOL_MAX=2 -n saas-platform` |
| `T+01:00` | Locust load test started (`100` concurrent users, `10/s` ramp). |
| `T+02:30` | p95 latency breached `500ms`; `HighP95Latency` alert fired in Alertmanager. |
| `T+03:15` | Connection acquisition timeouts (`connectionTimeoutMillis=5000`) triggered `5xx` responses; `HighErrorRate` (> 1%) fired. |
| `T+04:00` | On-call ran `python tools/sre_cli.py triage` and `python tools/sre_cli.py check-slo`. |
| `T+05:30` | Root cause confirmed in structured logs (`timeout exceeded when trying to connect`). |
| `T+06:30` | Remediation applied: `kubectl set env deployment/saas-api DB_POOL_MAX=10 -n saas-platform`. |
| `T+08:00` | Rolling update completed; p95 latency returned to `< 50ms` and 5xx rate dropped to `0%`. |

---

## 4. Root Cause Analysis (5 Whys)
1. **Why did API requests fail with 500/503?**  
   Database queries timed out waiting for a connection from the `pg.Pool`.
2. **Why did queries wait longer than 5 seconds for a connection?**  
   `DB_POOL_MAX` was set to `2` per pod while each pod received ~25 concurrent requests.
3. **Why wasn't the issue caught before traffic hit the pods?**  
   There was no automated alert on *pool wait queue depth* or *DB connection acquisition latency*, only on downstream HTTP 5xx and p95 latency.
4. **Why did all pods degrade together?**  
   The environment variable change rolled out across all replicas simultaneously without a canary check.

---

## 5. What Went Well
- **Observability:** Prometheus RED metrics and Grafana dashboards surfaced the latency spike and error rate immediately.
- **Self-Service Tooling:** `sre_cli.py triage` and `sre_cli.py check-slo` gave a 30-second situational overview without manual `kubectl` guesswork.
- **Readiness Probes:** `/readyz` failed closed when DB connections were blocked, protecting clients from hanging indefinitely.

## 6. What Could Be Improved
- Add a Prometheus gauge for active/waiting `pg.Pool` connections (`db_pool_waiting_count`) so saturation is alerted *before* 5xx errors occur.
- Enforce minimum `DB_POOL_MAX` validation at application startup.

---

## 7. Action Items

| Action | Owner | Priority | Status |
| :--- | :--- | :--- | :--- |
| Revert `DB_POOL_MAX` to `10` and document safe formula (`max_connections / max_pods`) | Platform Eng | P0 | ✅ Done |
| Add `DB_POOL_MAX` startup bounds warning in `app/src/db/pool.ts` | App Eng | P1 | 🔲 Planned |
| Add `db_pool_waiting_clients` gauge to `/metrics` & alert rule | SRE | P1 | 🔲 Planned |
