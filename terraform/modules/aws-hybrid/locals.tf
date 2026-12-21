data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_region" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  arn_prefix = "arn:${data.aws_partition.current.partition}"
  region     = data.aws_region.current.region
  ssm_arn    = "${local.arn_prefix}:ssm:${local.region}:${local.account_id}:parameter${var.ssm_prefix}"
  k8s_minor  = join(".", slice(split(".", var.kubernetes_version), 0, 2))
  tags       = { "k8s-homelab/cluster" = var.cluster_name }
}
