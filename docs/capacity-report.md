# Capacity Planning & Load Test Report

**Service:** `saas-api` (Node.js + PostgreSQL)  
**Environment:** AWS EKS (`t3.small` nodes) + RDS (`db.t4g.micro`)  
**Tool:** Locust (`tools/loadtest/locustfile.py`)  

---

## 1. Test Objectives
1. Measure maximum sustained RPS before breaching SLOs (**p95 < 500ms**, **5xx < 1%**).
2. Verify Kubernetes **HPA** scales from `2` → `6` pods under CPU load without dropping requests.
3. Identify the first bottleneck (CPU throttling vs. PostgreSQL connection pool exhaustion) and tune accordingly.

---

## 2. Test Scenarios

| Scenario | Users | Ramp Rate | Duration | Goal |
| :--- | :--- | :--- | :--- | :--- |
| **Baseline** | 50 | 5/s | 3m | Establish normal p50/p95/p99 latency |
| **Stress / Ramp** | 500 | 10/s | 5m | Find breaking point & trigger HPA |
| **Soak** | 150 | 10/s | 15m | Check for memory leaks or connection leaks |

---

## 3. Results (Before vs. After Tuning)

> Fill in your observed numbers from the live AWS run below.

| Metric | Baseline (Before Tuning) | Tuned (After Optimization) | SLO Target |
| :--- | :--- | :--- | :--- |
| **Max Sustained RPS** | _TBD req/s_ | _TBD req/s_ | — |
| **p50 Latency** | _TBD ms_ | _TBD ms_ | — |
| **p95 Latency** | _TBD ms_ | _TBD ms_ | `< 500 ms` |
| **p99 Latency** | _TBD ms_ | _TBD ms_ | — |
| **5xx Error Rate** | _TBD %_ | _TBD %_ | `< 1.0 %` |
| **HPA Replicas Observed** | `2` → `_TBD_` | `2` → `_TBD_` | `2–6` |

---

## 4. Bottlenecks Identified & Fixes Applied
1. **PostgreSQL Connection Pool (`DB_POOL_MAX`):**
   - *Observation:* At high concurrency across 6 pods (`6 * 10 = 60` max connections), `db.t4g.micro` (`max_connections ~ 85`) approached saturation.
   - *Tuning:* Balanced `DB_POOL_MAX=10` per pod with `statement_timeout=30000` and `connectionTimeoutMillis=5000`.
2. **Pod CPU Requests/Limits:**
   - *Observation:* HPA scaling lag if `requests.cpu` is too high/low.
   - *Tuning:* `requests.cpu=250m`, `limits.cpu=1000m`, HPA target `70%` with 30s scale-up stabilization.
