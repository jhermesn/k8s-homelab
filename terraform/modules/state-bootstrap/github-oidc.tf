# GitHub Actions to AWS without static keys (OIDC). Two roles:
#   plan: pull requests (read-only, state lock, and SSM secret reads)
#   apply: pushes to main, only from the protected environment
locals {
  gh_oidc_host  = "token.actions.githubusercontent.com"
  gh_sub_prefix = jsondecode(data.github_rest_api.oidc_sub.body).sub_claim_prefix
  account_id    = data.aws_caller_identity.current.account_id
  arn_prefix    = "arn:${data.aws_partition.current.partition}"
  region        = data.aws_region.current.region
}

# An AWS account holds one provider per URL: reuse it when another project created it.
resource "aws_iam_openid_connect_provider" "github" {
  count          = var.create_github_oidc_provider ? 1 : 0
  url            = "https://${local.gh_oidc_host}"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_openid_connect_provider" "github" {
  count = var.create_github_oidc_provider ? 0 : 1
  url   = "https://${local.gh_oidc_host}"
}

# The "sub" claim starts with the repository's prefix: "repo:<owner>/<name>", or
# "repo:<owner>@<id>/<name>@<id>" when the repository uses immutable subjects.
data "github_rest_api" "oidc_sub" {
  endpoint = "repos/${var.github_repository}/actions/oidc/customization/sub"
}

data "aws_iam_policy_document" "gh_trust" {
  for_each = {
    plan  = "${local.gh_sub_prefix}:pull_request"
    apply = "${local.gh_sub_prefix}:environment:${var.github_environment}"
  }

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [one(concat(aws_iam_openid_connect_provider.github[*].arn, data.aws_iam_openid_connect_provider.github[*].arn))]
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

# ---- shared: state and SSM secrets
data "aws_iam_policy_document" "state_and_secrets" {
  statement {
    sid       = "StateList"
    actions   = ["s3:ListBucket"]
    resources = [module.state.s3_bucket_arn]
  }

  statement {
    sid       = "StateRW"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${module.state.s3_bucket_arn}/*"]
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

# ---- apply: permissions required by the aws/ and cloudflare/ stacks.
# Residual risk: a holder of the apply role can create roles matching
# "${name_prefix}-*", which may enable privilege escalation. Mitigate with
# environment approval and branch protection on the site repository's main branch.
data "aws_iam_policy_document" "apply" {
  # checkov:skip=CKV_AWS_355: EC2/ASG do not support resource-level scoping well for VPC, launch template, and ASG creation.
  # checkov:skip=CKV_AWS_290: Same reason.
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
