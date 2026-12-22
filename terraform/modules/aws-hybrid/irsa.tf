# One role per ServiceAccount, using the same pattern as IRSA on EKS:
# trust = the cluster OIDC provider and sub "system:serviceaccount:<ns>:<sa>".
locals {
  irsa = merge(
    {
      external-secrets = {
        namespace       = "external-secrets"
        service_account = "ssm-reader"
        policy          = data.aws_iam_policy_document.external_secrets.json
      }
      etcd-backup = {
        namespace       = "kube-system"
        service_account = "etcd-backup"
        policy          = data.aws_iam_policy_document.etcd_backup.json
      }
      volume-backup = {
        namespace       = "kube-system"
        service_account = "volume-backup"
        policy          = data.aws_iam_policy_document.volume_backup.json
      }
    },
    var.spot_workers.enabled ? {
      cluster-autoscaler = {
        namespace       = "kube-system"
        service_account = "cluster-autoscaler"
        policy          = data.aws_iam_policy_document.cluster_autoscaler[0].json
      }
      join-token-publisher = {
        namespace       = "kube-system"
        service_account = "join-token-publisher"
        policy          = data.aws_iam_policy_document.join_token_publisher.json
      }
    } : {}
  )
}

data "aws_iam_policy_document" "irsa_trust" {
  for_each = local.irsa

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.cluster.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_issuer_host}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_issuer_host}:sub"
      values   = ["system:serviceaccount:${each.value.namespace}:${each.value.service_account}"]
    }
  }
}

resource "aws_iam_role" "irsa" {
  for_each           = local.irsa
  name               = "${var.cluster_name}-${each.key}"
  assume_role_policy = data.aws_iam_policy_document.irsa_trust[each.key].json
  tags               = local.tags
}

resource "aws_iam_role_policy" "irsa" {
  for_each = local.irsa
  name     = each.key
  role     = aws_iam_role.irsa[each.key].id
  policy   = each.value.policy
}

# ---- policies (least privilege)
data "aws_iam_policy_document" "external_secrets" {
  statement {
    sid       = "ReadClusterParams"
    actions   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath", "ssm:DescribeParameters"]
    resources = ["${local.ssm_arn}/*"]
  }

  statement {
    sid       = "DecryptSecureString"
    actions   = ["kms:Decrypt"]
    resources = [var.kms_key_arn]
  }
}

data "aws_iam_policy_document" "etcd_backup" {
  # Write-only: a compromised host cannot read or delete older backups (versioning, no DeleteObject).
  statement {
    sid       = "PutSnapshots"
    actions   = ["s3:PutObject"]
    resources = ["${module.etcd_backup.s3_bucket_arn}/etcd/*"]
  }

  statement {
    sid       = "EncryptWithCMK"
    actions   = ["kms:GenerateDataKey", "kms:Encrypt"]
    resources = [var.kms_key_arn]
  }
}

data "aws_iam_policy_document" "join_token_publisher" {
  # join-token CronJob (gitops/platform/cluster-autoscaler/config): writes only this parameter.
  statement {
    sid       = "PushJoinToken"
    actions   = ["ssm:GetParameter", "ssm:PutParameter"]
    resources = ["${local.ssm_arn}/spot-worker/kubeadm-token"]
  }

  statement {
    sid       = "SecureStringWithCMK"
    actions   = ["kms:Encrypt", "kms:Decrypt", "kms:GenerateDataKey"]
    resources = [var.kms_key_arn]
  }
}

data "aws_iam_policy_document" "volume_backup" {
  # restic reads the repository to deduplicate and deletes data past its retention.
  # No s3:DeleteObjectVersion: deleted data remains as noncurrent versions.
  statement {
    sid       = "ListRepository"
    actions   = ["s3:ListBucket", "s3:GetBucketLocation"]
    resources = [module.volume_backup.s3_bucket_arn]
  }

  statement {
    sid       = "ReadWriteRepository"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${module.volume_backup.s3_bucket_arn}/*"]
  }
}
