output "state_bucket_name" {
  description = "State bucket (backend.hcl for the aws/ and cloudflare/ stacks)"
  value       = aws_s3_bucket.state.bucket
}

output "kms_key_arn" {
  description = "CMK for SecureString parameters and backups (input to the aws/ stack)"
  value       = aws_kms_key.this.arn
}

output "github_plan_role_arn" {
  description = "AWS_ROLE_ARN_PLAN variable for the site repository"
  value       = aws_iam_role.gh["plan"].arn
}

output "github_apply_role_arn" {
  description = "AWS_ROLE_ARN_APPLY variable for the site repository"
  value       = aws_iam_role.gh["apply"].arn
}
