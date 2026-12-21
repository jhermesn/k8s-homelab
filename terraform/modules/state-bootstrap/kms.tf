data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_region" "current" {}

data "aws_iam_policy_document" "kms" {
  # checkov:skip=CKV_AWS_109: boilerplate "Enable IAM User Permissions" da AWS;
  # restringir arrisca lockout e o root pode alterar a key policy de qualquer forma.
  # checkov:skip=CKV_AWS_111: em key policy, "*" significa "esta chave".
  # checkov:skip=CKV_AWS_356: idem.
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

# CMK única dos SecureString do cluster (SSM) e do bucket de backup do etcd.
# Fica no bootstrap porque o token da Cloudflare usado pelo CI precisa existir
# no SSM antes do primeiro workflow.
resource "aws_kms_key" "this" {
  description         = "${var.name_prefix}: SSM SecureString + backups"
  enable_key_rotation = true
  policy              = data.aws_iam_policy_document.kms.json
}

resource "aws_kms_alias" "this" {
  name          = "alias/${var.name_prefix}"
  target_key_id = aws_kms_key.this.key_id
}
