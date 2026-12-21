# Segredos vindos de fora (tokens de terceiros): o Terraform só cria o
# parâmetro; o valor real entra por CLI e nunca passa por tfvars/state:
#   aws ssm put-parameter --overwrite --type SecureString --name <nome> --value '<valor>'
# O External Secrets Operator sincroniza para Secrets do cluster.
locals {
  manual_secrets = merge(
    {
      "cert-manager/cloudflare-api-token" = "Token Cloudflare (Zone > DNS Write + Zone > Zone Read) do DNS-01 do cert-manager"
      "grafana-cloud/token"               = "Cloud Access Policy token do Grafana Cloud (k8s-monitoring/OTel)"
      "argocd/site-repo-ssh-key"          = "Chave privada da deploy key read-only do repo do site (Argo CD)"
    },
    var.spot_workers.enabled ? {
      "spot-worker/tailscale-authkey" = "Authkey Tailscale (efêmera, pré-aprovada, com tag) ou OAuth client secret"
      # spot-worker/kubeadm-token: criado pelo PushSecret do ESO (não pode pré-existir).
      # spot-worker/kubeadm-ca-cert-hash: publicado pelo Ansible (role kubeadm).
    } : {}
  )
}

resource "aws_ssm_parameter" "manual" {
  for_each    = local.manual_secrets
  name        = "${var.ssm_prefix}/${each.key}"
  description = each.value
  type        = "SecureString"
  value       = "CHANGE_ME"
  key_id      = var.kms_key_arn
  tags        = local.tags

  lifecycle {
    ignore_changes = [value]
  }
}

# Chave secretbox do EncryptionConfiguration do kube-apiserver (32 bytes).
# Gerada aqui para sobreviver à reconstrução do nó: sem ela, um snapshot do
# etcd restaurado tem Secrets ilegíveis. Fica no state (bucket KMS, privado).
resource "random_bytes" "encryption_key" {
  length = 32
}

resource "aws_ssm_parameter" "encryption_key" {
  name        = "${var.ssm_prefix}/kube-apiserver/encryption-key"
  description = "Chave secretbox do EncryptionConfiguration (Secrets no etcd)"
  type        = "SecureString"
  value       = random_bytes.encryption_key.base64
  key_id      = var.kms_key_arn
  tags        = local.tags
}
