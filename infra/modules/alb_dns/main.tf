# =============================================================================
# Module: alb_dns
#
# ACM TLS certificate + Route 53 DNS alias record pointing at the ALB.
# The ALB itself is created by the AWS Load Balancer Controller in K8s
# (via the Ingress annotation) — this module just wires up the domain.
# =============================================================================

terraform {
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 5.0" }
  }
}

data "aws_route53_zone" "main" {
  name         = var.domain_name
  private_zone = false
}

# ── ACM Certificate — public TLS cert (DNS validated) ────────────────────────
resource "aws_acm_certificate" "api" {
  domain_name               = "api.${var.domain_name}"
  subject_alternative_names = ["*.${var.domain_name}"]
  validation_method         = "DNS"

  lifecycle {
    create_before_destroy = true
  }

  tags = { Name = "${var.project}-${var.environment}-acm-cert" }
}

# ── DNS Validation records ────────────────────────────────────────────────────
resource "aws_route53_record" "acm_validation" {
  for_each = {
    for dvo in aws_acm_certificate.api.domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      record = dvo.resource_record_value
      type   = dvo.resource_record_type
    }
  }

  allow_overwrite = true
  name            = each.value.name
  records         = [each.value.record]
  ttl             = 60
  type            = each.value.type
  zone_id         = data.aws_route53_zone.main.zone_id
}

resource "aws_acm_certificate_validation" "api" {
  certificate_arn         = aws_acm_certificate.api.arn
  validation_record_fqdns = [for record in aws_route53_record.acm_validation : record.fqdn]
}

# ── Route 53 Alias → ALB ─────────────────────────────────────────────────────
# ALB DNS name is passed in after the K8s Ingress creates it.
resource "aws_route53_record" "api" {
  zone_id = data.aws_route53_zone.main.zone_id
  name    = "api.${var.domain_name}"
  type    = "A"

  alias {
    name                   = var.alb_dns_name
    zone_id                = var.alb_zone_id
    evaluate_target_health = true
  }
}

output "certificate_arn"  { value = aws_acm_certificate.api.arn }
output "api_fqdn"          { value = aws_route53_record.api.fqdn }
