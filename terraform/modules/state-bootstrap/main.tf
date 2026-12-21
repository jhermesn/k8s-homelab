# checkov:skip=CKV2_AWS_62: No event consumer to notify; this state bucket has one operator.
# checkov:skip=CKV_AWS_18: Access logging requires another bucket for logs, adding
# disproportionate cost and complexity. CloudTrail provides account-level API auditing.
# checkov:skip=CKV_AWS_144: Cross-region replication would cost more than the
# infrastructure described by this state; cross-region disaster recovery is not required.
module "state" {
  source  = "terraform-aws-modules/s3-bucket/aws"
  version = "5.18.0"

  bucket = var.state_bucket_name

  versioning = { enabled = true }

  server_side_encryption_configuration = {
    rule = {
      apply_server_side_encryption_by_default = {
        sse_algorithm = "aws:kms"
      }
      bucket_key_enabled = true
    }
  }

  lifecycle_rule = [{
    id                                     = "expire-noncurrent-versions"
    enabled                                = true
    filter                                 = {}
    noncurrent_version_expiration          = { noncurrent_days = 90 }
    abort_incomplete_multipart_upload_days = 7
  }]

  attach_deny_insecure_transport_policy = true
}

