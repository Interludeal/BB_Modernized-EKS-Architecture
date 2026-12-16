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

  # Bucket and lock table are created by IaC/bootstrap (local state). Apply that first,
  # then `terraform init -migrate-state` here. Backend blocks cannot use variables.
  backend "s3" {
    bucket         = "bb-tfstate-027457927660"
    key            = "serverless/terraform.tfstate"
    region         = "ap-southeast-2"
    dynamodb_table = "bb-terraform-locks"
    encrypt        = true
  }
}

provider "aws" {
  region = var.aws_region
}
