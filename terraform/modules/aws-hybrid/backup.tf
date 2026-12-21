module "etcd_backup" {
  source  = "terraform-aws-modules/s3-bucket/aws"
  version = "5.18.0"

  # checkov:skip=CKV_AWS_18: Access logs need another bucket; CloudTrail provides API auditing.
  # checkov:skip=CKV_AWS_144: Cross-region replication would cost more than the infrastructure.
  # checkov:skip=CKV2_AWS_62: No event consumer is configured.
  bucket = var.etcd_backup_bucket_name
  tags   = local.tags

  versioning               = { enabled = true }
  control_object_ownership = true

  server_side_encryption_configuration = {
    rule = {
      apply_server_side_encryption_by_default = {
        sse_algorithm     = "aws:kms"
        kms_master_key_id = var.kms_key_arn
      }
      bucket_key_enabled = true
    }
  }

  lifecycle_rule = [{
    id                                     = "expire-snapshots"
    enabled                                = true
    filter                                 = {}
    expiration                             = { days = var.etcd_backup_retention_days }
    noncurrent_version_expiration          = { noncurrent_days = 7 }
    abort_incomplete_multipart_upload_days = 1
  }]

  attach_deny_insecure_transport_policy = true
}

