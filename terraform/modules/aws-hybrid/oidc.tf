# IRSA outside EKS: kube-apiserver signs ServiceAccount tokens with
# iss = this bucket URL. AWS fetches /.well-known/openid-configuration and
# /openid/v1/jwks here to validate tokens for AssumeRoleWithWebIdentity.
# Ansible (aws_identity role) publishes these documents from the API server.
#
# Requirement: account-level Block Public Access must allow public bucket policies
# (only this bucket is exempt, and only for two objects).
resource "aws_s3_bucket" "oidc" {
  # checkov:skip=CKV_AWS_18: Access logs for two static public documents do not justify another bucket.
  # checkov:skip=CKV_AWS_144: No cross-region disaster recovery requirement; Ansible republishes the documents.
  # checkov:skip=CKV2_AWS_62: No event consumer is configured.
  # checkov:skip=CKV_AWS_145: Public objects require SSE-S3; anonymous reads cannot decrypt KMS data.
  # checkov:skip=CKV2_AWS_61: No lifecycle rule is needed for two overwritten objects.
  bucket = var.oidc_bucket_name
  tags   = local.tags
}

resource "aws_s3_bucket_ownership_controls" "oidc" {
  bucket = aws_s3_bucket.oidc.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_versioning" "oidc" {
  bucket = aws_s3_bucket.oidc.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "oidc" {
  bucket = aws_s3_bucket.oidc.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "oidc" {
  # checkov:skip=CKV_AWS_54: Public policy is intentional for OIDC discovery.
  # checkov:skip=CKV_AWS_56: Same reason.
  bucket                  = aws_s3_bucket.oidc.id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = false
  restrict_public_buckets = false
}

data "aws_iam_policy_document" "oidc_bucket" {
  statement {
    sid       = "PublicReadDiscoveryOnly"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.oidc.arn}/.well-known/openid-configuration", "${aws_s3_bucket.oidc.arn}/openid/v1/jwks"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
  }

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.oidc.arn, "${aws_s3_bucket.oidc.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "oidc" {
  bucket     = aws_s3_bucket.oidc.id
  policy     = data.aws_iam_policy_document.oidc_bucket.json
  depends_on = [aws_s3_bucket_public_access_block.oidc]
}

locals {
  oidc_issuer_host = "${var.oidc_bucket_name}.s3.${local.region}.amazonaws.com"
}

# No thumbprint is needed: AWS validates the trusted CA chain used by S3.
resource "aws_iam_openid_connect_provider" "cluster" {
  url            = "https://${local.oidc_issuer_host}"
  client_id_list = ["sts.amazonaws.com"]
  tags           = local.tags
}
