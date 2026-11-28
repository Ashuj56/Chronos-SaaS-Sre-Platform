# Phase 2 — Zero-Downtime Rolling Update Test
#
# Run this script WHILE the kind cluster is live to prove the exit criteria:
# "Rolling updates complete with zero dropped connections"
#
# Prerequisites: kind cluster running, kubectl configured, wrk or hey installed
# Install hey (HTTP load generator):
#   go install github.com/rakyll/hey@latest
#   OR: choco install hey

$NAMESPACE = "saas-platform"
$SERVICE   = "saas-api"

Write-Host "=== Phase 2 Exit Criteria Verification ===" -ForegroundColor Cyan

# Step 1: Start background traffic
Write-Host "`n[1] Starting port-forward..." -ForegroundColor Yellow
$pf = Start-Process kubectl -ArgumentList "port-forward svc/$SERVICE 3000:80 -n $NAMESPACE" -PassThru
Start-Sleep -Seconds 2

# Step 2: Run continuous traffic in background (requires hey)
Write-Host "[2] Sending 300 requests at 10 RPS (30s)..." -ForegroundColor Yellow
$heyJob = Start-Job -ScriptBlock {
  hey -n 300 -c 10 -q 10 http://localhost:3000/healthz 2>&1
}

# Step 3: Trigger a rolling update mid-traffic (bump a label to force new pods)
Start-Sleep -Seconds 5
Write-Host "[3] Triggering rolling update (kubectl rollout restart)..." -ForegroundColor Yellow
kubectl rollout restart deployment/$SERVICE -n $NAMESPACE

# Step 4: Watch the rollout
Write-Host "[4] Watching rollout status..." -ForegroundColor Yellow
kubectl rollout status deployment/$SERVICE -n $NAMESPACE --timeout=120s

# Step 5: Collect hey results
Write-Host "`n[5] Traffic results (should show 0 non-2xx responses):" -ForegroundColor Yellow
Receive-Job -Job $heyJob -Wait

# Cleanup
Stop-Process -Id $pf.Id -Force -ErrorAction SilentlyContinue
Write-Host "`n✅ If 'Status code distribution' shows only [200]s — zero-downtime proven!" -ForegroundColor Green
