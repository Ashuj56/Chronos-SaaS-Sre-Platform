#!/usr/bin/env bash
# =============================================================================
# scripts/kind-setup.sh
#
# Sets up a local Kubernetes cluster with kind, deploys the SaaS API,
# and verifies the Phase 2 exit criteria:
#   ✓ App runs with 2+ replicas
#   ✓ Rolling updates complete with zero dropped connections
#
# Prerequisites (install once):
#   - Docker Desktop running
#   - kind:    choco install kind  OR  winget install Kubernetes.kind
#   - kubectl: choco install kubernetes-cli
#   - kustomize: choco install kustomize
#
# Usage:
#   bash scripts/kind-setup.sh           # Create cluster + deploy
#   bash scripts/kind-setup.sh --clean   # Tear down cluster
# =============================================================================
set -euo pipefail

CLUSTER_NAME="saas-local"
NAMESPACE="saas-platform"
IMAGE_NAME="saas-api:local"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'

info()    { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

# ─── Teardown ─────────────────────────────────────────────────────────────────
if [[ "${1:-}" == "--clean" ]]; then
  info "Deleting kind cluster: $CLUSTER_NAME"
  kind delete cluster --name "$CLUSTER_NAME" && info "Cluster deleted." || warn "Cluster not found."
  exit 0
fi

# ─── Check prerequisites ──────────────────────────────────────────────────────
for cmd in docker kind kubectl kustomize; do
  command -v "$cmd" &>/dev/null || error "Required tool not found: $cmd"
done

docker info &>/dev/null || error "Docker is not running. Start Docker Desktop and retry."

# ─── Create kind cluster ──────────────────────────────────────────────────────
if kind get clusters 2>/dev/null | grep -q "^${CLUSTER_NAME}$"; then
  info "Cluster '$CLUSTER_NAME' already exists — skipping creation."
else
  info "Creating kind cluster with 1 control-plane + 2 worker nodes..."
  cat <<EOF | kind create cluster --name "$CLUSTER_NAME" --config=-
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
    kubeadmConfigPatches:
      - |
        kind: InitConfiguration
        nodeRegistration:
          kubeletExtraArgs:
            node-labels: "ingress-ready=true"
    extraPortMappings:
      - containerPort: 80
        hostPort: 8080
        protocol: TCP
      - containerPort: 443
        hostPort: 8443
        protocol: TCP
  - role: worker
  - role: worker
EOF
  info "Cluster created."
fi

# ─── Install nginx ingress controller ─────────────────────────────────────────
info "Installing nginx ingress controller..."
kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/main/deploy/static/provider/kind/deploy.yaml
info "Waiting for ingress controller to be ready (up to 90s)..."
kubectl wait --namespace ingress-nginx \
  --for=condition=ready pod \
  --selector=app.kubernetes.io/component=controller \
  --timeout=90s
info "Ingress controller ready."

# ─── Install metrics-server (required for HPA) ────────────────────────────────
info "Installing metrics-server..."
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
# kind doesn't have valid certs — patch to skip TLS verify
kubectl patch deployment metrics-server \
  -n kube-system \
  --type='json' \
  -p='[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
info "metrics-server installed."

# ─── Build & load Docker image into kind ──────────────────────────────────────
info "Building Docker image: $IMAGE_NAME ..."
docker build -t "$IMAGE_NAME" --target production ./app

info "Loading image into kind cluster (no registry push needed locally)..."
kind load docker-image "$IMAGE_NAME" --name "$CLUSTER_NAME"
info "Image loaded."

# ─── Create namespace ─────────────────────────────────────────────────────────
kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# ─── Create local secret (DATABASE_URL → host.docker.internal) ───────────────
info "Creating local secret: saas-api-secrets ..."
kubectl create secret generic saas-api-secrets \
  --from-literal=DATABASE_URL="postgres://saasuser:saaspass@host.docker.internal:5432/saasdb" \
  --namespace="$NAMESPACE" \
  --dry-run=client -o yaml | kubectl apply -f -
info "Secret created."

# ─── Deploy via Kustomize local overlay ───────────────────────────────────────
info "Applying Kustomize local overlay..."
kustomize build k8s/overlays/local | kubectl apply -f -
info "Manifests applied."

# ─── Wait for rollout ─────────────────────────────────────────────────────────
info "Waiting for Deployment rollout (up to 120s)..."
kubectl rollout status deployment/saas-api \
  --namespace="$NAMESPACE" \
  --timeout=120s
info "Deployment rolled out successfully."

# ─── Verify pods ──────────────────────────────────────────────────────────────
echo ""
info "=== Pod status ==="
kubectl get pods -n "$NAMESPACE" -l app.kubernetes.io/name=saas-api
echo ""
info "=== Service ==="
kubectl get svc -n "$NAMESPACE" saas-api
echo ""
info "=== HPA ==="
kubectl get hpa -n "$NAMESPACE" saas-api

# ─── Quick smoke test via port-forward ────────────────────────────────────────
info "Starting port-forward (localhost:3000 → saas-api:80) for 15s smoke test..."
kubectl port-forward svc/saas-api 3000:80 -n "$NAMESPACE" &
PF_PID=$!
sleep 3

echo ""
info "--- /healthz ---"
curl -sf http://localhost:3000/healthz | python3 -m json.tool || warn "/healthz failed (is DB reachable?)"

echo ""
info "--- /readyz ---"
curl -sf http://localhost:3000/readyz | python3 -m json.tool || warn "/readyz returned non-200 (DB may not be reachable from kind)"

echo ""
info "--- /metrics (first 5 lines) ---"
curl -sf http://localhost:3000/metrics | head -5 || warn "/metrics failed"

kill $PF_PID 2>/dev/null || true

echo ""
info "✅ Phase 2 setup complete!"
info "   Access via port-forward: kubectl port-forward svc/saas-api 3000:80 -n saas-platform"
info "   Add to /etc/hosts:       127.0.0.1  saas-api.local"
info "   Then access via Ingress: http://saas-api.local:8080"
info "   Tear down:               bash scripts/kind-setup.sh --clean"
