variable "aws_region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "ap-northeast-2"
}

variable "project_name" {
  description = "Short name used as a prefix for resource names/tags"
  type        = string
  default     = "bb"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidrs" {
  description = "CIDRs for the public subnets (no NAT gateway; EKS nodes and EC2 live here)"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]
}

variable "cluster_name" {
  description = "EKS cluster name"
  type        = string
  default     = "bb-eks"
}

variable "cluster_version" {
  description = "Kubernetes version for the EKS control plane. Re-check this is still in EKS standard support before apply -- extended support bills the control plane at a much higher hourly rate."
  type        = string
  default     = "1.32"
}

variable "node_instance_type" {
  description = "Instance type for the EKS managed node group (minimum spec)"
  type        = string
  default     = "t3.small"
}

variable "node_desired_size" {
  description = "Desired number of worker nodes"
  type        = number
  default     = 1
}

variable "node_min_size" {
  description = "Minimum number of worker nodes"
  type        = number
  default     = 1
}

variable "node_max_size" {
  description = "Maximum number of worker nodes"
  type        = number
  default     = 2
}

variable "postgres_instance_type" {
  description = "Instance type for the standalone PostgreSQL EC2 host (minimum spec)"
  type        = string
  default     = "t3.micro"
}

variable "postgres_volume_size_gb" {
  description = "Root/data volume size (GB) for the PostgreSQL EC2 host"
  type        = number
  default     = 20
}

variable "allowed_ssh_cidrs" {
  description = "CIDRs allowed to SSH into the PostgreSQL EC2 host. Empty = no SSH access."
  type        = list(string)
  default     = []
}

variable "alb_controller_namespace" {
  description = "Kubernetes namespace where the AWS Load Balancer Controller service account lives"
  type        = string
  default     = "kube-system"
}

variable "alb_controller_service_account" {
  description = "Kubernetes service account name used by the AWS Load Balancer Controller"
  type        = string
  default     = "aws-load-balancer-controller"
}

variable "eso_namespace" {
  description = "Kubernetes namespace where the External Secrets Operator service account lives"
  type        = string
  default     = "external-secrets"
}

variable "eso_service_account" {
  description = "Kubernetes service account name used by External Secrets Operator"
  type        = string
  default     = "external-secrets"
}
