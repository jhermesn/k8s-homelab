output "oidc_issuer_url" {
  description = "--service-account-issuer do kube-apiserver"
  value       = "https://${local.oidc_issuer_host}"
}

output "oidc_provider_arn" {
  description = "IAM OIDC provider do cluster"
  value       = aws_iam_openid_connect_provider.cluster.arn
}

output "irsa_role_arns" {
  description = "Roles IRSA por componente (anotação eks.amazonaws.com/role-arn)"
  value       = { for k, r in aws_iam_role.irsa : k => r.arn }
}

output "autoscaling_group_name" {
  description = "ASG dos workers Spot"
  value       = try(aws_autoscaling_group.spot_worker[0].name, null)
}

output "manual_secret_parameters" {
  description = "Parâmetros SSM a preencher com aws ssm put-parameter --overwrite"
  value       = [for p in aws_ssm_parameter.manual : p.name if !endswith(p.name, "kubeadm-join-command")]
}
