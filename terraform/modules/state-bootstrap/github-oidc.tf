# GitHub Actions -> AWS sem chave estática (OIDC). Duas roles:
#   plan : PRs (read-only + lock do state + leitura dos segredos do SSM)
#   apply: push na main, só a partir do environment protegido
locals {
  gh_oidc_host = "token.actions.githubusercontent.com"
  account_id   = data.aws_caller_identity.current.account_id
  arn_prefix   = "arn:${data.aws_partition.current.partition}"
  region       = data.aws_region.current.region
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://${local.gh_oidc_host}"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_policy_document" "gh_trust" {
  for_each = {
    plan  = "repo:${var.github_repository}:pull_request"
    apply = "repo:${var.github_repository}:environment:${var.github_environment}"
  }

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.gh_oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.gh_oidc_host}:sub"
      values   = [each.value]
    }
  }
}

resource "aws_iam_role" "gh" {
  for_each             = data.aws_iam_policy_document.gh_trust
  name                 = "${var.name_prefix}-gha-terraform-${each.key}"
  assume_role_policy   = each.value.json
  max_session_duration = 3600
}

# ---- comum: state + segredos do SSM
data "aws_iam_policy_document" "state_and_secrets" {
  statement {
    sid       = "StateList"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn]
  }

  statement {
    sid       = "StateRW"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.state.arn}/*"]
  }

  statement {
    sid       = "ReadClusterSecrets"
    actions   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
    resources = ["${local.arn_prefix}:ssm:${local.region}:${local.account_id}:parameter${var.ssm_prefix}/*"]
  }

  statement {
    sid       = "UseCMK"
    actions   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey", "kms:DescribeKey"]
    resources = [aws_kms_key.this.arn]
  }
}

resource "aws_iam_role_policy" "state_and_secrets" {
  for_each = aws_iam_role.gh
  name     = "state-and-secrets"
  role     = each.value.id
  policy   = data.aws_iam_policy_document.state_and_secrets.json
}

resource "aws_iam_role_policy_attachment" "plan_readonly" {
  role       = aws_iam_role.gh["plan"].name
  policy_arn = "${local.arn_prefix}:iam::aws:policy/ReadOnlyAccess"
}

# ---- apply: o necessário para os stacks aws/ e cloudflare/.
# Risco residual documentado: quem controla a role de apply cria roles
# "${name_prefix}-*" (escalonamento possível). Mitigação: environment
# protegido com aprovação + branch protection na main do repo do site.
data "aws_iam_policy_document" "apply" {
  # checkov:skip=CKV_AWS_355: EC2/ASG não suportam bem resource-level scoping para criação de VPC/LT/ASG.
  # checkov:skip=CKV_AWS_290: idem.
  statement {
    sid       = "Compute"
    actions   = ["ec2:*", "autoscaling:*"]
    resources = ["*"]
  }

  statement {
    sid       = "IAMRead"
    actions   = ["iam:Get*", "iam:List*"]
    resources = ["*"]
  }

  statement {
    sid = "IAMManageOwn"
    actions = [
      "iam:CreateRole", "iam:DeleteRole", "iam:UpdateRole", "iam:UpdateAssumeRolePolicy", "iam:TagRole", "iam:UntagRole",
      "iam:PutRolePolicy", "iam:DeleteRolePolicy", "iam:AttachRolePolicy", "iam:DetachRolePolicy",
      "iam:CreateInstanceProfile", "iam:DeleteInstanceProfile", "iam:AddRoleToInstanceProfile",
      "iam:RemoveRoleFromInstanceProfile", "iam:TagInstanceProfile", "iam:PassRole",
      "iam:CreateServiceLinkedRole",
    ]
    resources = [
      "${local.arn_prefix}:iam::${local.account_id}:role/${var.name_prefix}-*",
      "${local.arn_prefix}:iam::${local.account_id}:instance-profile/${var.name_prefix}-*",
      "${local.arn_prefix}:iam::${local.account_id}:role/aws-service-role/*",
    ]
  }

  statement {
    sid = "IAMOIDCProviders"
    actions = [
      "iam:CreateOpenIDConnectProvider", "iam:DeleteOpenIDConnectProvider", "iam:TagOpenIDConnectProvider",
      "iam:UpdateOpenIDConnectProviderThumbprint", "iam:AddClientIDToOpenIDConnectProvider",
      "iam:RemoveClientIDFromOpenIDConnectProvider",
    ]
    resources = ["${local.arn_prefix}:iam::${local.account_id}:oidc-provider/*"]
  }

  statement {
    sid     = "SSMOwnParams"
    actions = ["ssm:*"]
    resources = [
      "${local.arn_prefix}:ssm:${local.region}:${local.account_id}:parameter${var.ssm_prefix}/*",
    ]
  }

  statement {
    sid       = "SSMDescribeAndPublicAMI"
    actions   = ["ssm:DescribeParameters", "ssm:GetParameter", "ssm:GetParameters"]
    resources = ["*"]
  }

  statement {
    sid     = "ManagedBuckets"
    actions = ["s3:*"]
    resources = [
      "${local.arn_prefix}:s3:::${var.managed_bucket_prefix}*",
      "${local.arn_prefix}:s3:::${var.managed_bucket_prefix}*/*",
    ]
  }

  statement {
    sid       = "KMSGrants"
    actions   = ["kms:CreateGrant", "kms:ListGrants", "kms:RevokeGrant"]
    resources = [aws_kms_key.this.arn]
  }
}

resource "aws_iam_role_policy" "apply" {
  name   = "terraform-apply"
  role   = aws_iam_role.gh["apply"].id
  policy = data.aws_iam_policy_document.apply.json
}
