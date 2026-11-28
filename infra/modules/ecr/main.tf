# =============================================================================
# Module: ecr
#
# Private container registry for the SaaS API Docker images.
# Features:
#   • Image scanning on push (detects CVEs automatically)
#   • Lifecycle policy: keep the 10 most recent tagged images
#   • Immutable tags: prevents an image tag from being overwritten
# =============================================================================

terraform {
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 5.0" }
  }
}

resource "aws_ecr_repository" "api" {
  name                 = "${var.project}/${var.environment}/saas-api"
  image_tag_mutability = "IMMUTABLE"   # Once pushed, a tag is permanent

  image_scanning_configuration {
    scan_on_push = true   # Triggered after every push; results visible in console
  }

  tags = { Name = "${var.project}-${var.environment}-ecr" }
}

# ── Lifecycle policy — keep last 10 images ────────────────────────────────────
resource "aws_ecr_lifecycle_policy" "api" {
  repository = aws_ecr_repository.api.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Keep the 10 most recent images tagged with a git SHA"
        selection = {
          tagStatus     = "tagged"
          tagPrefixList = ["sha-"]
          countType     = "imageCountMoreThan"
          countNumber   = 10
        }
        action = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "Remove untagged images after 1 day"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 1
        }
        action = { type = "expire" }
      }
    ]
  })
}

# ── Repository policy — restrict pull to EKS node IAM role ───────────────────
resource "aws_ecr_repository_policy" "api" {
  repository = aws_ecr_repository.api.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowEKSNodePull"
        Effect = "Allow"
        Principal = {
          AWS = var.eks_node_role_arn
        }
        Action = [
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage",
          "ecr:BatchCheckLayerAvailability"
        ]
      }
    ]
  })
}
