variable "aws_region" {
  description = "AWS region for the SQS queue and Lambda function"
  type        = string
  default     = "ap-southeast-2"
}

variable "project_name" {
  description = "Prefix used for naming the queue, function and role"
  type        = string
  default     = "bb-sqs-postgres-consumer"
}

variable "postgres_secret_name" {
  description = "Secrets Manager secret (username, password, host) created by IaC"
  type        = string
  default     = "bb/app/postgres"
}

variable "package_dir" {
  description = "Directory to zip (src/ + production node_modules). Empty = Serverless/lambda."
  type        = string
  default     = ""
}
