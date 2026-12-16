variable "aws_region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "ap-southeast-2"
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
  # An allow-list (not a deny-list) on purpose: a deny-list of stale versions
  # just goes stale itself and silently lets the *next* expired version
  # through unnoticed (this happened already: 1.32 -> 1.33, both now past
  # standard support). An allow-list fails shut on every version except the
  # ones confirmed current, forcing a conscious re-check at apply time.
  #
  # Confirmed in EKS standard support as of 2026-12-16. Before every apply,
  # re-verify against
  # https://docs.aws.amazon.com/eks/latest/userguide/kubernetes-versions-standard.html
  # and replace this list with whatever is actually current then -- extended
  # support bills the control plane at roughly 6x the standard hourly rate.
  description = "Kubernetes version for the EKS control plane. Must be one of the versions in the validation allow-list below, which must be kept current by hand."
  type        = string
  default     = "1.36"

  validation {
    condition     = contains(["1.35", "1.36", "1.37"], var.cluster_version)
    error_message = "cluster_version must be one of the versions confirmed in EKS standard support (extended-support pricing applies to the control plane otherwise). Re-check AWS docs and update this allow-list to the currently-supported versions."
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
  default     = 2
}

variable "node_min_size" {
  description = "Minimum number of worker nodes"
  type        = number
  default     = 2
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

variable "eso_secret_names" {
  description = "Secrets Manager secret names External Secrets Operator may read (must match remoteRef.key in App/k8s)"
  type        = list(string)
  default     = ["bb/app/postgres"]
}

variable "github_repository" {
  # Immutable form OWNER@OWNER_ID/REPO@REPO_ID (see github-oidc.tf for why the IDs are required).
  # Verify with: gh api repos/<owner>/<repo>/actions/oidc/customization/sub
  description = "Repo allowed to assume the GitHub Actions ECR push role via OIDC, as OWNER@OWNER_ID/REPO@REPO_ID"
  type        = string
  default     = "Interludeal@102371470/BB_Modernized-EKS-Architecture@1498949337"
}

variable "admin_user_name" {
  description = "IAM user that gets cluster-admin kubectl access"
  type        = string
  default     = "BB"
}
