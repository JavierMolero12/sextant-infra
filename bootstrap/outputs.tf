output "state_bucket" {
  description = "Bucket holding the demo Terraform state. Used as -backend-config=bucket=... and as the TF_STATE_BUCKET repository variable."
  value       = aws_s3_bucket.state.bucket
}

output "readonly_role_arn" {
  description = "Role the sextant agent and the sextant-readonly CLI profile assume."
  value       = aws_iam_role.readonly.arn
}

output "ci_plan_role_arn" {
  description = "Role for pull request plans. Repository variable AWS_PLAN_ROLE_ARN."
  value       = aws_iam_role.ci_plan.arn
}

output "ci_apply_role_arn" {
  description = "Role for applies on main. Repository variable AWS_APPLY_ROLE_ARN."
  value       = aws_iam_role.ci_apply.arn
}
