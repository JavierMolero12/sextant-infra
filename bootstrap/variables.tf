variable "aws_region" {
  description = "Region where everything is created."
  type        = string
  default     = "eu-north-1"
}

variable "admin_role_name" {
  description = "IAM role behind the sextant-admin CLI profile (console login). The only identity allowed to assume sextant-readonly."
  type        = string
  default     = "AccountFullAccessRole"
}

variable "github_repo" {
  description = "GitHub repository (owner/name) whose workflows may assume the CI roles."
  type        = string
  default     = "JavierMolero12/sextant-infra"
}
