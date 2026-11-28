<#
.SYNOPSIS
  End-to-end AWS Deployment & Live Demo Runbook (Phases 3, 5, 6)
  Run each section step-by-step in PowerShell after configuring `aws configure`.
#>

$ErrorActionPreference = "Stop"
$AWS_REGION = "us-east-1"
$PROJECT    = "saas-platform"
$ENV        = "dev"
$NAMESPACE  = "saas-platform"

Write-Host "=== Step 1: Verify AWS Credentials ===" -ForegroundColor Cyan
$ACCOUNT_ID = (aws sts get-caller-identity --query Account --output text)
Write-Host "Authenticated as AWS Account: $ACCOUNT_ID" -ForegroundColor Green

Write-Host "`n=== Step 2: Bootstrap Remote State (Run ONCE) ===" -ForegroundColor Cyan
Push-Location "infra/bootstrap"
terraform init
terraform apply -auto-approve
$STATE_BUCKET = terraform output -raw state_bucket_name
$LOCK_TABLE   = terraform output -raw lock_table_name
Pop-Location
Write-Host "State Bucket: $STATE_BUCKET | Lock Table: $LOCK_TABLE" -ForegroundColor Green

Write-Host "`n=== Step 3: Provision AWS Infra (VPC, EKS, ECR, RDS) ===" -ForegroundColor Cyan
Write-Host "Make sure infra/environments/dev/main.tf backend.bucket = '$STATE_BUCKET'" -ForegroundColor Yellow
Push-Location "infra/environments/dev"
terraform init
terraform plan -var-file="dev.tfvars"
terraform apply -var-file="dev.tfvars" -auto-approve
$CLUSTER_NAME = terraform output -raw eks_cluster_name
$ECR_URL      = terraform output -raw ecr_repository_url
$SECRET_ARN   = terraform output -raw db_secret_arn
Pop-Location

Write-Host "`n=== Step 4: Configure kubectl for EKS ===" -ForegroundColor Cyan
aws eks update-kubeconfig --region $AWS_REGION --name $CLUSTER_NAME
kubectl get nodes

Write-Host "`n=== Step 5: Build & Push Docker Image to ECR ===" -ForegroundColor Cyan
aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin "$ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com"
$GIT_SHA = (git rev-parse --short HEAD)
docker build -t "${ECR_URL}:sha-${GIT_SHA}" --target production ./app
docker push "${ECR_URL}:sha-${GIT_SHA}"

Write-Host "`n=== Step 6: Seed K8s Secret from AWS Secrets Manager & Deploy App ===" -ForegroundColor Cyan
kubectl create namespace $NAMESPACE --dry-run=client -o yaml | kubectl apply -f -
$DB_URL = aws secretsmanager get-secret-value --secret-id $SECRET_ARN --query SecretString --output text
kubectl create secret generic saas-api-secrets --from-literal=DATABASE_URL="$DB_URL" -n $NAMESPACE --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -k k8s/base
kubectl set image deployment/saas-api saas-api="${ECR_URL}:sha-${GIT_SHA}" -n $NAMESPACE
kubectl rollout status deployment/saas-api -n $NAMESPACE --timeout=300s

Write-Host "`n=== Step 7: Install Observability (Prometheus + Grafana) ===" -ForegroundColor Cyan
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack `
  --namespace monitoring --create-namespace `
  -f k8s/observability/helm-values.yaml
kubectl apply -f k8s/observability/prometheus-rules.yaml

Write-Host "`n=== Deployment Complete! ===" -ForegroundColor Green
Write-Host "Port-forward Grafana:    kubectl port-forward svc/monitoring-grafana 3001:80 -n monitoring"
Write-Host "Port-forward Prometheus: kubectl port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090 -n monitoring"
Write-Host "Port-forward API:        kubectl port-forward svc/saas-api 3000:80 -n saas-platform"
Write-Host "Run SRE Triage:          python tools/sre_cli.py triage"
Write-Host "Run SLO Check:           python tools/sre_cli.py check-slo"
Write-Host "Run Load Test:           locust -f tools/loadtest/locustfile.py --host http://localhost:3000"
Write-Host "Teardown when done:      cd infra/environments/dev && terraform destroy -var-file=dev.tfvars" -ForegroundColor Yellow
