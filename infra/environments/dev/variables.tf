variable "aws_region"         { 
    type = string 
    default = "us-east-1"     
    }

variable "project"            { 
    type = string 
    default = "saas-platform" 
    }

variable "environment"        { 
    type = string
    default = "dev"            
    }

variable "vpc_cidr"           { 
    type = string
    default = "10.0.0.0/16" 
    }

variable "kubernetes_version" {
    type = string
    default = "1.36" 
    }

variable "node_instance_type" { 
    type = string
    default = "t3.small" 
    }

variable "node_desired"       { 
    type = number 
    default = 2 
    }

variable "node_min"           { 
    type = number
    default = 2 
    }

variable "node_max"           { 
    type = number
    default = 4 
    }

variable "db_instance_class"  { 
    type = string
    default = "db.t4g.micro" 
    }

variable "domain_name"        { 
    type = string 
    default = ""
    description = "Root domain in Route 53 (optional)" 
    }
