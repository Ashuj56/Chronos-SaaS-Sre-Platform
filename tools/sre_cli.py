#!/usr/bin/env python3
"""
SRE CLI — Self-service developer tooling for the SaaS Platform.

Reduces toil by wrapping common on-call and day-to-day SRE tasks into
one-command operations. Demonstrates the "reduce toil" competency from
the job description.

Commands:
  migrate     Run database migrations safely (with dry-run support)
  triage      Instant on-call triage: pod health, restarts, recent errors
  check-slo   Query Prometheus to verify error budget and p95 latency SLOs
  rollout     Watch a Kubernetes rollout and report when it's healthy

Usage:
  python tools/sre_cli.py migrate --db-url <url>
  python tools/sre_cli.py triage --namespace saas-platform
  python tools/sre_cli.py check-slo --prometheus http://localhost:9090
  python tools/sre_cli.py rollout --deployment saas-api

Install dependencies:
  pip install -r tools/requirements.txt
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
import time
import urllib.request
import urllib.error
from datetime import datetime, timezone
from typing import Any


# ═══════════════════════════════════════════════════════════════════════════════
# Colour helpers (no external deps — use ANSI codes)
# ═══════════════════════════════════════════════════════════════════════════════

class C:
    RED    = "\033[91m"
    GREEN  = "\033[92m"
    YELLOW = "\033[93m"
    CYAN   = "\033[96m"
    BOLD   = "\033[1m"
    RESET  = "\033[0m"


def ok(msg: str)   -> None: print(f"{C.GREEN}✓{C.RESET}  {msg}")
def err(msg: str)  -> None: print(f"{C.RED}✗{C.RESET}  {msg}", file=sys.stderr)
def warn(msg: str) -> None: print(f"{C.YELLOW}⚠{C.RESET}  {msg}")
def info(msg: str) -> None: print(f"{C.CYAN}→{C.RESET}  {msg}")
def header(msg: str) -> None:
    print(f"\n{C.BOLD}{C.CYAN}{'═' * 60}{C.RESET}")
    print(f"{C.BOLD}  {msg}{C.RESET}")
    print(f"{C.BOLD}{C.CYAN}{'═' * 60}{C.RESET}\n")


def now_utc() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


# ═══════════════════════════════════════════════════════════════════════════════
# kubectl helpers
# ═══════════════════════════════════════════════════════════════════════════════

def kubectl(args: list[str], check: bool = True) -> subprocess.CompletedProcess[str]:
    """Run a kubectl command and return the CompletedProcess."""
    cmd = ["kubectl"] + args
    return subprocess.run(cmd, capture_output=True, text=True, check=check)


def kubectl_json(args: list[str]) -> Any:
    """Run kubectl with -o json and return parsed JSON."""
    result = kubectl(args + ["-o", "json"])
    return json.loads(result.stdout)


# ═══════════════════════════════════════════════════════════════════════════════
# Command: migrate
# ═══════════════════════════════════════════════════════════════════════════════

def cmd_migrate(args: argparse.Namespace) -> int:
    """
    Run database migrations safely.
    Uses psql to execute migration SQL files in order.
    Supports --dry-run to preview without committing.
    """
    header("Database Migration")

    import os
    import glob

    migration_dir = args.migration_dir
    db_url = args.db_url or os.environ.get("DATABASE_URL")

    if not db_url:
        err("DATABASE_URL not set. Pass --db-url or set the DATABASE_URL env var.")
        return 1

    sql_files = sorted(glob.glob(f"{migration_dir}/*.sql"))

    if not sql_files:
        warn(f"No .sql files found in {migration_dir}")
        return 0

    info(f"Found {len(sql_files)} migration file(s):")
    for f in sql_files:
        print(f"    {os.path.basename(f)}")

    if args.dry_run:
        warn("DRY RUN — no changes will be applied.")
        return 0

    for sql_file in sql_files:
        info(f"Applying: {os.path.basename(sql_file)}")
        result = subprocess.run(
            ["psql", db_url, "-f", sql_file, "-v", "ON_ERROR_STOP=1"],
            capture_output=True, text=True
        )
        if result.returncode != 0:
            err(f"Migration failed: {sql_file}")
            print(result.stderr, file=sys.stderr)
            return 1
        ok(f"Applied: {os.path.basename(sql_file)}")

    ok("All migrations applied successfully.")
    return 0


# ═══════════════════════════════════════════════════════════════════════════════
# Command: triage
# ═══════════════════════════════════════════════════════════════════════════════

def cmd_triage(args: argparse.Namespace) -> int:
    """
    On-call triage: pod health, restart counts, recent error logs.
    Run this FIRST when paged — gives a 30-second situational overview.
    """
    ns = args.namespace
    deployment = args.deployment
    header(f"On-Call Triage — {deployment} in {ns}")

    # ── 1. Pod overview ───────────────────────────────────────────────────────
    info("Pod status:")
    pods = kubectl_json(["get", "pods", "-n", ns, "-l", f"app.kubernetes.io/name={deployment}"])
    any_unhealthy = False

    for pod in pods.get("items", []):
        name   = pod["metadata"]["name"]
        phase  = pod["status"].get("phase", "Unknown")
        ready  = all(
            cs.get("ready", False)
            for cs in pod["status"].get("containerStatuses", [])
        )
        restarts = sum(
            cs.get("restartCount", 0)
            for cs in pod["status"].get("containerStatuses", [])
        )

        status_icon = C.GREEN + "●" + C.RESET if (phase == "Running" and ready) else C.RED + "●" + C.RESET
        restart_flag = f"  {C.RED}⚠ {restarts} restarts{C.RESET}" if restarts > 0 else ""

        print(f"  {status_icon} {name}  [{phase}]  ready={ready}{restart_flag}")

        if not ready or restarts > 2:
            any_unhealthy = True

    # ── 2. HPA status ─────────────────────────────────────────────────────────
    print()
    info("HPA (autoscaler) status:")
    try:
        hpa = kubectl_json(["get", "hpa", deployment, "-n", ns])
        spec   = hpa["spec"]
        status = hpa["status"]
        current = status.get("currentReplicas", "?")
        desired = status.get("desiredReplicas", "?")
        min_r   = spec.get("minReplicas", "?")
        max_r   = spec.get("maxReplicas", "?")
        cpu_util = status.get("currentMetrics", [{}])[0].get("resource", {}).get("current", {}).get("averageUtilization", "?")
        print(f"  Replicas: {current} current / {desired} desired  (min={min_r} max={max_r})")
        print(f"  CPU utilisation: {cpu_util}%")
        if isinstance(desired, int) and isinstance(max_r, int) and desired >= max_r:
            warn("HPA is at max replicas — scaling ceiling reached!")
            any_unhealthy = True
    except Exception as e:
        warn(f"Could not fetch HPA: {e}")

    # ── 3. Recent error logs ───────────────────────────────────────────────────
    print()
    info(f"Recent ERROR logs (last {args.log_lines} lines across all pods):")
    result = kubectl(
        ["logs", f"deployment/{deployment}", "-n", ns,
         "--tail", str(args.log_lines), "--all-containers", "--prefix"],
        check=False
    )
    error_lines = [l for l in result.stdout.splitlines() if '"level":"error"' in l.lower() or 'error' in l.lower()]

    if error_lines:
        warn(f"Found {len(error_lines)} error log line(s):")
        for line in error_lines[:20]:
            print(f"  {C.RED}{line}{C.RESET}")
    else:
        ok("No error log lines found in recent output.")

    # ── 4. Summary ────────────────────────────────────────────────────────────
    print()
    if any_unhealthy:
        err("⚡ Triage summary: UNHEALTHY — investigate pods above.")
        print(f"\n  Suggested next steps:")
        print(f"    kubectl describe pod -n {ns} -l app.kubernetes.io/name={deployment}")
        print(f"    kubectl logs -n {ns} -l app.kubernetes.io/name={deployment} --previous")
        return 1
    else:
        ok("⚡ Triage summary: All pods healthy.")
        return 0


# ═══════════════════════════════════════════════════════════════════════════════
# Command: check-slo
# ═══════════════════════════════════════════════════════════════════════════════

def _prom_query(base_url: str, query: str) -> float | None:
    """Execute an instant Prometheus query and return the scalar result."""
    encoded = urllib.parse.quote(query)
    url = f"{base_url}/api/v1/query?query={encoded}"
    try:
        with urllib.request.urlopen(url, timeout=10) as resp:
            data = json.loads(resp.read())
        results = data.get("data", {}).get("result", [])
        if not results:
            return None
        return float(results[0]["value"][1])
    except Exception:
        return None


import urllib.parse  # noqa: E402  (placed here to keep imports near usage)


def cmd_check_slo(args: argparse.Namespace) -> int:
    """
    Query Prometheus to report current SLO status:
      • Error rate (target < 1%)
      • p95 latency (target < 500ms)
    """
    header("SLO Status Check")
    base = args.prometheus.rstrip("/")
    window = args.window
    any_breach = False

    # ── Error rate ────────────────────────────────────────────────────────────
    error_rate_query = (
        f"sum(rate(http_requests_total{{status_code=~'5..'}}[{window}])) "
        f"/ sum(rate(http_requests_total[{window}]))"
    )
    error_rate = _prom_query(base, error_rate_query)

    if error_rate is None:
        warn("Could not fetch error rate from Prometheus (is it running?)")
    else:
        pct = error_rate * 100
        threshold = 1.0
        label = f"{pct:.3f}%  (SLO: < {threshold}%)"
        if pct > threshold:
            err(f"Error Rate: {label}  ← BREACH")
            any_breach = True
        else:
            ok(f"Error Rate: {label}")

    # ── p95 Latency ───────────────────────────────────────────────────────────
    latency_query = (
        f"histogram_quantile(0.95, "
        f"sum(rate(http_request_duration_seconds_bucket[{window}])) by (le))"
    )
    p95 = _prom_query(base, latency_query)

    if p95 is None:
        warn("Could not fetch p95 latency from Prometheus")
    else:
        ms = p95 * 1000
        threshold_ms = 500.0
        label = f"{ms:.1f}ms  (SLO: < {threshold_ms}ms)"
        if ms > threshold_ms:
            err(f"p95 Latency: {label}  ← BREACH")
            any_breach = True
        else:
            ok(f"p95 Latency: {label}")

    # ── Request rate ──────────────────────────────────────────────────────────
    rps_query = f"sum(rate(http_requests_total[{window}]))"
    rps = _prom_query(base, rps_query)
    if rps is not None:
        info(f"Request Rate: {rps:.2f} req/s  (window={window})")

    print()
    if any_breach:
        err("SLO BREACH detected — check Grafana dashboards and alerts.")
        return 1
    else:
        ok("All SLOs within budget.")
        return 0


# ═══════════════════════════════════════════════════════════════════════════════
# Command: rollout
# ═══════════════════════════════════════════════════════════════════════════════

def cmd_rollout(args: argparse.Namespace) -> int:
    """
    Watch a Kubernetes rollout and tail readiness status until complete.
    Useful during CI/CD deploys to get real-time pod readiness feedback.
    """
    ns         = args.namespace
    deployment = args.deployment
    timeout    = args.timeout
    header(f"Rollout Watch — {deployment}")

    info(f"Watching rollout (timeout: {timeout}s)...")
    start = time.time()
    result = kubectl(
        ["rollout", "status", f"deployment/{deployment}",
         "-n", ns, f"--timeout={timeout}s"],
        check=False
    )

    elapsed = int(time.time() - start)

    if result.returncode == 0:
        ok(f"Rollout completed successfully in {elapsed}s.")
        # Print final pod status
        print()
        kubectl(["get", "pods", "-n", ns, "-l", f"app.kubernetes.io/name={deployment}"])
        return 0
    else:
        err(f"Rollout failed or timed out after {elapsed}s.")
        print(result.stderr, file=sys.stderr)
        warn("Run triage to investigate:")
        print(f"  python tools/sre_cli.py triage --deployment {deployment} --namespace {ns}")
        return 1


# ═══════════════════════════════════════════════════════════════════════════════
# CLI entrypoint
# ═══════════════════════════════════════════════════════════════════════════════

def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="sre_cli",
        description="SRE self-service CLI — reduce toil, increase engineering self-service.",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=__doc__,
    )
    sub = parser.add_subparsers(dest="command", required=True)

    # migrate
    p_migrate = sub.add_parser("migrate", help="Run database migrations")
    p_migrate.add_argument("--db-url",       default=None, help="PostgreSQL connection string (overrides DATABASE_URL)")
    p_migrate.add_argument("--migration-dir", default="app/src/db/migrations", help="Directory containing .sql migration files")
    p_migrate.add_argument("--dry-run",      action="store_true", help="Preview migrations without applying")

    # triage
    p_triage = sub.add_parser("triage", help="On-call triage: pods, HPA, error logs")
    p_triage.add_argument("--namespace",  default="saas-platform")
    p_triage.add_argument("--deployment", default="saas-api")
    p_triage.add_argument("--log-lines",  type=int, default=50)

    # check-slo
    p_slo = sub.add_parser("check-slo", help="Verify error budget and latency SLOs against Prometheus")
    p_slo.add_argument("--prometheus", default="http://localhost:9090", help="Prometheus base URL")
    p_slo.add_argument("--window",     default="5m", help="Prometheus query window, e.g. 5m, 1h")

    # rollout
    p_rollout = sub.add_parser("rollout", help="Watch a K8s Deployment rollout")
    p_rollout.add_argument("--namespace",  default="saas-platform")
    p_rollout.add_argument("--deployment", default="saas-api")
    p_rollout.add_argument("--timeout",    type=int, default=300)

    return parser


def main() -> None:
    parser = build_parser()
    args   = parser.parse_args()

    print(f"\n{C.BOLD}SRE CLI  •  {now_utc()}{C.RESET}")

    dispatch = {
        "migrate":   cmd_migrate,
        "triage":    cmd_triage,
        "check-slo": cmd_check_slo,
        "rollout":   cmd_rollout,
    }

    fn = dispatch.get(args.command)
    if not fn:
        parser.print_help()
        sys.exit(1)

    sys.exit(fn(args))


if __name__ == "__main__":
    main()
