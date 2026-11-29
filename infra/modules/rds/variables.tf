variable "project"            { 
    type = string 
    }
variable "environment"        { 
    type = string 
    }
variable "private_subnet_ids" { 
    type = list(string) 
    }
variable "rds_sg_id"          { 
    type = string 
    }

variable "db_name"            { 
    type = string 
    default = "saasdb" 
    }
variable "db_username"        { 
    type = string 
    default = "saasuser" 
    }
variable "db_instance_class"  { 
    type = string 
    default = "db.t4g.micro" 
    }
variable "allocated_storage"  { 
    type = number 
    default = 20 
    }
variable "multi_az"           { 
    type = bool 
    default = false 
    }
variable "deletion_protection"{ 
    type = bool 
    default = false 
    }

output "db_endpoint"          { value = aws_db_instance.postgres.endpoint }
output "db_secret_arn"        { value = aws_secretsmanager_secret.db_url.arn }
output "db_secret_name"       { value = aws_secretsmanager_secret.db_url.name }
