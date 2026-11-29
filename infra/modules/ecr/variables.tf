variable "project"           { type = string }
variable "environment"       { type = string }
variable "eks_node_role_arn" { type = string }

output "repository_url" { value = aws_ecr_repository.api.repository_url }
output "repository_arn" { value = aws_ecr_repository.api.arn }
