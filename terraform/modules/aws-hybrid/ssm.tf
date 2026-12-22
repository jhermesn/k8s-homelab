# External tokens: Terraform creates only the parameter. Set the real value with
# the CLI. value_wo is write-only: with `value`, every refresh would copy the real
# secret into the state.
#   aws ssm put-parameter --overwrite --type SecureString --name <name> --value '<value>'
# External Secrets Operator syncs the values to cluster Secrets.
locals {
  manual_secrets = merge(
    {
      "cert-manager/cloudflare-api-token" = "Cloudflare token (Zone > DNS Write and Zone > Zone Read) for cert-manager DNS-01"
      "grafana-cloud/token"               = "Grafana Cloud Access Policy token (k8s-monitoring/OTel)"
      "argocd/site-repo-ssh-key"          = "Private key for the site's read-only deploy key (Argo CD)"
    },
    var.spot_workers.enabled ? {
      "spot-worker/tailscale-authkey" = "Tailscale auth key (ephemeral, pre-approved, tagged) or OAuth client secret"
      # spot-worker/kubeadm-token: written by the join-token CronJob.
      # spot-worker/kubeadm-ca-cert-hash: published by the Ansible kubeadm role.
    } : {}
  )
}

resource "aws_ssm_parameter" "manual" {
  for_each         = local.manual_secrets
  name             = "${var.ssm_prefix}/${each.key}"
  description      = each.value
  type             = "SecureString"
  value_wo         = "CHANGE_ME"
  value_wo_version = 1
  key_id           = var.kms_key_arn
  tags             = local.tags

  lifecycle {
    # Never write the placeholder over a real value.
    ignore_changes = [value_wo_version]
  }
}

# kube-apiserver EncryptionConfiguration secretbox key (32 bytes).
# Generated here so it survives node replacement. Without it, Secrets in a
# restored etcd snapshot cannot be read. Stored in state (private KMS-encrypted bucket).
resource "random_bytes" "encryption_key" {
  length = 32
}

resource "aws_ssm_parameter" "encryption_key" {
  name        = "${var.ssm_prefix}/kube-apiserver/encryption-key"
  description = "EncryptionConfiguration secretbox key (Secrets in etcd)"
  type        = "SecureString"
  value       = random_bytes.encryption_key.base64
  key_id      = var.kms_key_arn
  tags        = local.tags
}

# Password of the restic repository. Without it the volume backups cannot be read.
resource "random_bytes" "restic_password" {
  length = 32
}

resource "aws_ssm_parameter" "restic_password" {
  name        = "${var.ssm_prefix}/volume-backup/restic-password"
  description = "restic repository password (application volume backups)"
  type        = "SecureString"
  value       = random_bytes.restic_password.base64
  key_id      = var.kms_key_arn
  tags        = local.tags
}
