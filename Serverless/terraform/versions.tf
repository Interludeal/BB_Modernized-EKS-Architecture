terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }

  # TODO(account-link): add an S3/DynamoDB remote backend once the AWS account is connected.
  # Left as local state for now so `terraform init`/`validate` work without AWS access.
}

provider "aws" {
  region = var.aws_region
}
