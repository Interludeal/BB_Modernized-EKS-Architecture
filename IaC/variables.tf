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
  # 1.33 is a placeholder, not a confirmed-good value: EKS standard-support
  # windows are ~14 months per minor version, so this will go stale again.
  # Before every apply, check
  # https://docs.aws.amazon.com/eks/latest/userguide/kubernetes-versions-standard.html
  # and bump both this default and the validation list below -- extended
  # support bills the control plane at roughly 6x the standard hourly rate.
  description = "Kubernetes version for the EKS control plane. Must be a version still in EKS standard support -- verify against AWS docs before apply, do not trust this default blindly."
  type        = string
  default     = "1.33"

  validation {
    # Confirmed past end-of-standard-support as of 2026-12-16 (reviewer-verified for 1.32).
    condition     = !contains(["1.21", "1.22", "1.23", "1.24", "1.25", "1.26", "1.27", "1.28", "1.29", "1.30", "1.31", "1.32"], var.cluster_version)
    error_message = "cluster_version is past EKS standard support (extended-support pricing applies to the control plane). Pick the current standard-support version from AWS docs and add the version you're replacing to this validation list."
  }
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
