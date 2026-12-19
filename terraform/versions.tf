terraform {
  required_version = ">= 1.6"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.80"
    }
    awscc = {
      source  = "hashicorp/awscc"
      version = "~> 1.0"
    }
  }
  # State stays OUT of git (.gitignore). Optional remote state: copy
  # backend.tf.example to backend.tf (see docs/adr/0005-terraform-state.md).
}

provider "awscc" {
  region = var.region
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project = "css4003-final"
      Owner   = var.prefix
      Managed = "terraform"
    }
  }
}
