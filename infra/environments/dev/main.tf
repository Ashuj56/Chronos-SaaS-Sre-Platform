# =============================================================================
# Root module — dev environment
#
# Wires all modules together for the dev environment.
#
# Usage:
#   cd infra/environments/dev
#   terraform init
#   terraform plan -var-file="dev.tfvars"
#   terraform apply -var-file="dev.tfvars"
#   terraform destroy -var-file="dev.tfvars"
# =============================================================================

terraform {
  required_version = ">= 1.7"

  required_providers {
    aws        = { source = "hashicorp/aws",       version = "~> 5.0" }
    helm       = { source = "hashicorp/helm",      version = "~> 2.0" }
    kubernetes = { source = "hashicorp/kubernetes", version = "~> 2.0" }
    random     = { source = "hashicorp/random",    version = "~> 3.0" }
    tls        = { source = "hashicorp/tls",       version = "~> 4.0" }
  }

  # ── Remote state — created by infra/bootstrap ──────────────────────────────
  # Replace bucket/dynamodb_table with outputs from bootstrap:
  #   cd infra/bootstrap && terraform output
  backend "s3" {
    bucket         = "REPLACE_WITH_BOOTSTRAP_OUTPUT_state_bucket_name"
    key            = "dev/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "saas-platform-tflock"
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = var.project
      Environment = var.environment
      ManagedBy   = "terraform"
      Repository  = "github.com/your-org/saas-platform"
    }
  }
}

# ── VPC ───────────────────────────────────────────────────────────────────────
module "vpc" {
  source      = "../../modules/vpc"
  project     = var.project
  environment = var.environment
  vpc_cidr    = var.vpc_cidr
}

# ── EKS ──────────────────────────────────────────────────────────────────────
module "eks" {
  source               = "../../modules/eks"
  project              = var.project
  environment          = var.environment
  private_subnet_ids   = module.vpc.private_subnet_ids
  public_subnet_ids    = module.vpc.public_subnet_ids
  eks_nodes_sg_id      = module.vpc.eks_nodes_sg_id
  node_instance_type   = var.node_instance_type
  node_desired         = var.node_desired
  node_min             = var.node_min
  node_max             = var.node_max
  kubernetes_version   = var.kubernetes_version
}

# ── ECR ──────────────────────────────────────────────────────────────────────
module "ecr" {
  source           = "../../modules/ecr"
  project          = var.project
  environment      = var.environment
  eks_node_role_arn = module.eks.node_role_arn
}

# ── RDS ──────────────────────────────────────────────────────────────────────
module "rds" {
  source              = "../../modules/rds"
  project             = var.project
  environment         = var.environment
  private_subnet_ids  = module.vpc.private_subnet_ids
  rds_sg_id           = module.vpc.rds_sg_id
  db_instance_class   = var.db_instance_class
  multi_az            = false             # Single-AZ in dev; true in prod
  deletion_protection = false             # Allow destroy in dev
}

# ── ALB + DNS + TLS (optional — requires a real Route 53 domain) ──────────────
# Uncomment once you have a domain registered in Route 53
# module "alb_dns" {
#   source      = "../../modules/alb_dns"
#   project     = var.project
#   environment = var.environment
#   domain_name = var.domain_name
#   alb_dns_name = "FILL_AFTER_INGRESS_CREATES_ALB"
#   alb_zone_id  = "FILL_FROM_AWS_DOCS"
# }

# ── Outputs ───────────────────────────────────────────────────────────────────
output "eks_cluster_name"    { value = module.eks.cluster_name }
output "eks_cluster_endpoint"{ value = module.eks.cluster_endpoint }
output "ecr_repository_url"  { value = module.ecr.repository_url }
output "db_secret_arn"       { value = module.rds.db_secret_arn }
output "db_secret_name"      { value = module.rds.db_secret_name }
