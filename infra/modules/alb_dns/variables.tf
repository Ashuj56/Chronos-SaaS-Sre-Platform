variable "project"      { type = string }
variable "environment"  { type = string }
variable "domain_name"  { type = string; description = "Root hosted zone domain, e.g. yourdomain.com" }
variable "alb_dns_name" { type = string; description = "DNS name of the ALB created by the K8s Ingress" }
variable "alb_zone_id"  { type = string; description = "Hosted zone ID of the ALB (from AWS docs per region)" }
