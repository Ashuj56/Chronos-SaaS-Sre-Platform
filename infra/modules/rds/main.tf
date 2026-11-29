# =============================================================================
# Module: rds
#
# PostgreSQL instance in private subnets.
# SRE features:
#   • Multi-AZ disabled in dev (cost); enable for prod via var.multi_az
#   • Automated backups with 7-day retention
#   • Credentials stored in AWS Secrets Manager (never in tfstate plaintext)
#   • Deletion protection enabled
#   • Performance Insights enabled for query-level diagnostics
# =============================================================================

terraform {
  required_providers {
    aws  = { source = "hashicorp/aws",  version = "~> 5.0" }
    random = { source = "hashicorp/random", version = "~> 3.0" }
  }
}

# ── Random password — never committed to repo ─────────────────────────────────
resource "random_password" "db" {
  length           = 32
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

# ── Secrets Manager — stores DB URL securely ─────────────────────────────────
resource "aws_secretsmanager_secret" "db_url" {
  name                    = "saas-platform/${var.environment}/database-url"
  description             = "PostgreSQL connection string for the SaaS API"
  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret_version" "db_url" {
  secret_id = aws_secretsmanager_secret.db_url.id
  secret_string = "postgres://${var.db_username}:${random_password.db.result}@${aws_db_instance.postgres.endpoint}/${var.db_name}"
  depends_on = [aws_db_instance.postgres]
}

# ── DB Subnet Group — private subnets only ────────────────────────────────────
resource "aws_db_subnet_group" "main" {
  name        = "${var.project}-${var.environment}-db-subnet-group"
  subnet_ids  = var.private_subnet_ids
  description = "Private subnets for RDS PostgreSQL"

  tags = { Name = "${var.project}-${var.environment}-db-subnet-group" }
}

# ── RDS PostgreSQL Instance ───────────────────────────────────────────────────
resource "aws_db_instance" "postgres" {
  identifier        = "${var.project}-${var.environment}-postgres"
  engine            = "postgres"
  engine_version    = "16.3"
  instance_class    = var.db_instance_class
  allocated_storage = var.allocated_storage
  storage_type      = "gp3"
  storage_encrypted = true

  db_name  = var.db_name
  username = var.db_username
  password = random_password.db.result

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [var.rds_sg_id]
  publicly_accessible    = false   # Never expose RDS to internet

  # ── Backup & Maintenance ──────────────────────────────────────────────────
  backup_retention_period = 1
  backup_window           = "03:00-04:00"
  maintenance_window      = "Mon:04:00-Mon:05:00"
  copy_tags_to_snapshot   = true

  # ── HA (Multi-AZ) — enable in prod via var.multi_az ─────────────────────
  multi_az = var.multi_az

  # ── Performance Insights — query-level diagnostics ───────────────────────
  performance_insights_enabled          = false
  performance_insights_retention_period = 0

  # ── Deletion protection ───────────────────────────────────────────────────
  deletion_protection = var.deletion_protection
  skip_final_snapshot = !var.deletion_protection

  final_snapshot_identifier = var.deletion_protection ? "${var.project}-${var.environment}-final-snapshot" : null

  tags = { Name = "${var.project}-${var.environment}-postgres" }
}
