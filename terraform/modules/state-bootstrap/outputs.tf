output "state_bucket_name" {
  description = "Bucket do state (backend.hcl dos stacks aws/ e cloudflare/)"
  value       = aws_s3_bucket.state.bucket
}

output "kms_key_arn" {
  description = "CMK dos SecureString/backups (input do stack aws/)"
  value       = aws_kms_key.this.arn
}

output "github_plan_role_arn" {
  description = "Variável AWS_ROLE_ARN_PLAN do repo do site"
  value       = aws_iam_role.gh["plan"].arn
}

output "github_apply_role_arn" {
  description = "Variável AWS_ROLE_ARN_APPLY do repo do site"
  value       = aws_iam_role.gh["apply"].arn
}
