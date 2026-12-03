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

variable "github_sub_prefix" {
  description = <<-EOT
    Start of the OIDC `sub` claim GitHub signs for this repository; the CI roles trust only it.
    New repositories use the immutable form repo:<owner>@<owner_id>/<repo>@<repo_id>, so a
    deleted repo re-created under the same name gets a new id and no access. Read the exact
    value with: gh api repos/<owner>/<repo>/actions/oidc/customization/sub (sub_claim_prefix).
  EOT
  type        = string
  default     = "repo:JavierMolero12@198362616/sextant-infra@1478132314"

  validation {
    condition     = startswith(var.github_sub_prefix, "repo:") && !endswith(var.github_sub_prefix, ":")
    error_message = "github_sub_prefix must look like repo:<owner>@<id>/<repo>@<id>, with no trailing colon."
  }
}
