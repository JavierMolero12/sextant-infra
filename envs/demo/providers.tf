terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

variable "aws_region" {
  description = "Region of the demo environment."
  type        = string
  default     = "eu-north-1"
}

provider "aws" {
  region = var.aws_region
}
