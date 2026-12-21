# IRSA fora do EKS: o kube-apiserver assina tokens de ServiceAccount com
# iss = URL deste bucket; a AWS busca /.well-known/openid-configuration e
# /openid/v1/jwks aqui para validar o token em AssumeRoleWithWebIdentity.
# Os documentos são publicados pelo Ansible (role aws_identity), pois vêm do apiserver.
#
# Requisito: o Block Public Access da CONTA não pode bloquear bucket policies
# públicas (só o deste bucket é liberado, e só para 2 objetos).
resource "aws_s3_bucket" "oidc" {
  # checkov:skip=CKV_AWS_18: logs de acesso de 2 documentos públicos e estáticos não justificam outro bucket.
  # checkov:skip=CKV_AWS_144: sem requisito de DR cross-region; o Ansible republica.
  # checkov:skip=CKV2_AWS_62: sem consumidor de eventos.
  # checkov:skip=CKV_AWS_145: objetos públicos precisam de SSE-S3 (leitura anônima não decripta KMS).
  # checkov:skip=CKV2_AWS_61: sem ciclo de vida; 2 objetos sobrescritos.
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
  # checkov:skip=CKV_AWS_54: policy pública intencional (discovery OIDC).
  # checkov:skip=CKV_AWS_56: idem.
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

# Sem thumbprint: a AWS valida a cadeia de CAs conhecidas (o S3 usa uma delas).
resource "aws_iam_openid_connect_provider" "cluster" {
  url            = "https://${local.oidc_issuer_host}"
  client_id_list = ["sts.amazonaws.com"]
  tags           = local.tags
}
