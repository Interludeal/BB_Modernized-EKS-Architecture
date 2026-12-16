terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }

  # Bucket and lock table are created by IaC/bootstrap (local state). Apply that first,
  # then `terraform init -migrate-state` here. Backend blocks cannot use variables.
  backend "s3" {
    bucket         = "bb-tfstate-027457927660"
    key            = "iac/terraform.tfstate"
    region         = "ap-southeast-2"
    dynamodb_table = "bb-terraform-locks"
    encrypt        = true
  }
}
