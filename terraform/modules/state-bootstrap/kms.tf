data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_region" "current" {}

data "aws_iam_policy_document" "kms" {
  # checkov:skip=CKV_AWS_109: AWS "Enable IAM User Permissions" boilerplate;
  # narrowing it risks lockout, and the root user can change the key policy anyway.
  # checkov:skip=CKV_AWS_111: In a key policy, "*" means "this key".
  # checkov:skip=CKV_AWS_356: Same reason.
  statement {
    sid       = "EnableIAMUserPermissions"
    effect    = "Allow"
    actions   = ["kms:*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }
}

# Single CMK for cluster SSM SecureString parameters and the etcd backup bucket.
# Created during bootstrap because the Cloudflare token used by CI must exist
# in SSM before the first workflow runs.
resource "aws_kms_key" "this" {
  description         = "${var.name_prefix}: SSM SecureString parameters and backups"
  enable_key_rotation = true
  policy              = data.aws_iam_policy_document.kms.json
}

resource "aws_kms_alias" "this" {
  name          = "alias/${var.name_prefix}"
  target_key_id = aws_kms_key.this.key_id
}
