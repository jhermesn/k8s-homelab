# IRSA outside EKS: kube-apiserver signs ServiceAccount tokens with
# iss = this bucket URL. AWS fetches /.well-known/openid-configuration and
# /openid/v1/jwks here to validate tokens for AssumeRoleWithWebIdentity.
# Terraform publishes the static discovery document, which IAM reads when it creates
# the provider. Ansible (aws_identity role) publishes the JWKS, because the signing
# key only exists after kubeadm init.
#
# Requirement: account-level Block Public Access must allow public bucket policies
# (only this bucket is exempt, and only for two objects).
module "oidc" {
  source  = "terraform-aws-modules/s3-bucket/aws"
  version = "5.18.0"

  # checkov:skip=CKV_AWS_18: Access logs for two static public documents do not justify another bucket.
  # checkov:skip=CKV_AWS_144: No cross-region disaster recovery requirement; Terraform and Ansible republish the documents.
  # checkov:skip=CKV2_AWS_62: No event consumer is configured.
  # checkov:skip=CKV_AWS_145: Public objects keep S3's default SSE-S3; anonymous reads cannot decrypt KMS data.
  # checkov:skip=CKV2_AWS_61: No lifecycle rule is needed for two overwritten objects.
  bucket = var.oidc_bucket_name
  tags   = local.tags

  versioning               = { enabled = true }
  control_object_ownership = true

  # checkov:skip=CKV_AWS_54: Public policy is intentional for OIDC discovery.
  # checkov:skip=CKV_AWS_56: Same reason.
  block_public_policy     = false
  restrict_public_buckets = false

  attach_policy                         = true
  policy                                = data.aws_iam_policy_document.oidc_bucket.json
  attach_deny_insecure_transport_policy = true
}

data "aws_iam_policy_document" "oidc_bucket" {
  statement {
    sid       = "PublicReadDiscoveryOnly"
    actions   = ["s3:GetObject"]
    resources = ["${module.oidc.s3_bucket_arn}/.well-known/openid-configuration", "${module.oidc.s3_bucket_arn}/openid/v1/jwks"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
  }
}

locals {
  oidc_issuer_host = "${var.oidc_bucket_name}.s3.${local.region}.amazonaws.com"
}

resource "aws_s3_object" "openid_configuration" {
  bucket       = module.oidc.s3_bucket_id
  key          = ".well-known/openid-configuration"
  content_type = "application/json"
  content = jsonencode({
    issuer                                = "https://${local.oidc_issuer_host}"
    jwks_uri                              = "https://${local.oidc_issuer_host}/openid/v1/jwks"
    response_types_supported              = ["id_token"]
    subject_types_supported               = ["public"]
    id_token_signing_alg_values_supported = ["RS256"]
  })
}

# No thumbprint is needed: AWS validates the trusted CA chain used by S3.
resource "aws_iam_openid_connect_provider" "cluster" {
  url            = "https://${local.oidc_issuer_host}"
  client_id_list = ["sts.amazonaws.com"]
  tags           = local.tags

  # IAM fetches the discovery document through the public bucket policy.
  depends_on = [module.oidc, aws_s3_object.openid_configuration]
}
