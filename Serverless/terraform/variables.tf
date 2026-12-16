variable "aws_region" {
  description = "AWS region for the SQS queue and Lambda function"
  type        = string
  default     = "ap-northeast-2"
}

variable "project_name" {
  description = "Prefix used for naming the queue, function and role"
  type        = string
  default     = "bb-sqs-postgres-consumer"
}

# TODO(account-link): wire to the IaC stack's `public_subnet_ids` output once it's applied.
# The IaC VPC has no NAT gateway and uses public subnets + security groups only, so this
# is public subnet IDs, not private ones.
variable "vpc_subnet_ids" {
  description = "Public subnet IDs the Lambda ENIs attach to (must route to the PostgreSQL EC2 instance)"
  type        = list(string)
  default     = []
}

variable "vpc_security_group_ids" {
  description = "Security group IDs allowing egress to the PostgreSQL EC2 instance on 5432"
  type        = list(string)
  default     = []
}

variable "postgres_secret_arn" {
  description = "Secrets Manager ARN holding PGHOST/PGPORT/PGDATABASE/PGUSER/PGPASSWORD for the consumer"
  type        = string
  default     = ""
}
