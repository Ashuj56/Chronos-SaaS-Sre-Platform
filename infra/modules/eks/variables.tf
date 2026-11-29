variable "project"              { type = string }
variable "environment"          { type = string }
variable "kubernetes_version"   { 
    type = string 
    default = "1.36" 
    }
variable "private_subnet_ids"   { type = list(string) }
variable "public_subnet_ids"    { type = list(string) }
variable "eks_nodes_sg_id"      { type = string }
variable "node_instance_type"   { 
    type = string
    default = "t3.small" 
    }
variable "node_desired"         { 
    type = number
    default = 2 
    }
variable "node_min"             { 
    type = number
    default = 2 
    }
variable "node_max"             { 
    type = number
    default = 4 
    }

output "cluster_name"           { value = aws_eks_cluster.main.name }
output "cluster_endpoint"       { value = aws_eks_cluster.main.endpoint }
output "cluster_ca"             { value = aws_eks_cluster.main.certificate_authority[0].data }
output "oidc_provider_arn"      { value = aws_iam_openid_connect_provider.eks.arn }
output "node_role_arn"          { value = aws_iam_role.eks_nodes.arn }
