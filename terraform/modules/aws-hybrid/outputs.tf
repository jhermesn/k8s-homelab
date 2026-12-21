output "oidc_issuer_url" {
  description = "kube-apiserver --service-account-issuer value"
  value       = "https://${local.oidc_issuer_host}"
}

output "oidc_provider_arn" {
  description = "Cluster IAM OIDC provider"
  value       = aws_iam_openid_connect_provider.cluster.arn
}

output "irsa_role_arns" {
  description = "IRSA roles by component (eks.amazonaws.com/role-arn annotation)"
  value       = { for k, r in aws_iam_role.irsa : k => r.arn }
}

output "autoscaling_group_name" {
  description = "Spot worker ASG"
  value       = try(aws_autoscaling_group.spot_worker[0].name, null)
}

output "manual_secret_parameters" {
  description = "SSM parameters to populate with aws ssm put-parameter --overwrite"
  value       = [for p in aws_ssm_parameter.manual : p.name]
}
