# Applied by .github/workflows/terraform.yml (plan on pull requests, apply on main).
locals {
  cfg = yamldecode(file("${path.module}/../../cluster-config.yaml"))
}

terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
  backend "s3" {
    key          = "k8s-homelab/aws.tfstate"
    use_lockfile = true
    # Bucket and region are passed with -backend-config (GitHub variables).
  }
}

provider "aws" {
  region = local.cfg.aws.region
  default_tags {
    tags = { ManagedBy = "terraform", Repo = "homelab-site" }
  }
}

data "aws_kms_alias" "cluster" {
  name = "alias/${local.cfg.cluster.name}"
}

module "aws" {
  source = "git::https://github.com/<OWNER>/k8s-homelab.git//terraform/modules/aws-hybrid?ref=main"

  cluster_name               = local.cfg.cluster.name
  kubernetes_version         = local.cfg.cluster.kubernetesVersion
  dual_stack                 = local.cfg.cluster.dualStack
  api_endpoint               = local.cfg.cluster.apiEndpoint
  ssm_prefix                 = local.cfg.aws.ssmPrefix
  kms_key_arn                = data.aws_kms_alias.cluster.target_key_arn
  oidc_bucket_name           = local.cfg.aws.oidcBucket
  etcd_backup_bucket_name    = local.cfg.aws.etcdBackupBucket
  etcd_backup_retention_days = local.cfg.aws.etcdBackupRetentionDays
  spot_workers = {
    enabled         = local.cfg.aws.spotWorkers.enabled
    instance_types  = local.cfg.aws.spotWorkers.instanceTypes
    max_size        = local.cfg.aws.spotWorkers.maxSize
    root_volume_gib = local.cfg.aws.spotWorkers.rootVolumeGiB
  }
}

output "aws" {
  value = module.aws
}
