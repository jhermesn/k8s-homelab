resource "aws_s3_bucket" "etcd_backup" {
  # checkov:skip=CKV_AWS_18: Access logs need another bucket; CloudTrail provides API auditing.
  # checkov:skip=CKV_AWS_144: Cross-region replication would cost more than the infrastructure.
  # checkov:skip=CKV2_AWS_62: No event consumer is configured.
  bucket = var.etcd_backup_bucket_name
  tags   = local.tags
}

resource "aws_s3_bucket_ownership_controls" "etcd_backup" {
  bucket = aws_s3_bucket.etcd_backup.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_versioning" "etcd_backup" {
  bucket = aws_s3_bucket.etcd_backup.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "etcd_backup" {
  bucket = aws_s3_bucket.etcd_backup.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = var.kms_key_arn
    }
    bucket_key_enabled = true # Reduces KMS requests and cost.
  }
}

resource "aws_s3_bucket_public_access_block" "etcd_backup" {
  bucket                  = aws_s3_bucket.etcd_backup.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "etcd_backup" {
  bucket = aws_s3_bucket.etcd_backup.id

  rule {
    id     = "expire-snapshots"
    status = "Enabled"
    filter {}

    expiration {
      days = var.etcd_backup_retention_days
    }

    noncurrent_version_expiration {
      noncurrent_days = 7
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }
}

data "aws_iam_policy_document" "etcd_backup_bucket" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.etcd_backup.arn, "${aws_s3_bucket.etcd_backup.arn}/*"]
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

resource "aws_s3_bucket_policy" "etcd_backup" {
  bucket = aws_s3_bucket.etcd_backup.id
  policy = data.aws_iam_policy_document.etcd_backup_bucket.json
}
