# Run once with local administrator credentials (SSO). State is intentionally local:
# this creates the bucket used as the backend by the other stacks.
#   terraform init && terraform apply
# Store this directory's terraform.tfstate outside Git (for example, in a password manager).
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
  }
}

provider "aws" {
  region = local.cfg.aws.region
}

module "bootstrap" {
  source = "git::https://github.com/<OWNER>/k8s-homelab.git//terraform/modules/state-bootstrap?ref=main"

  name_prefix           = local.cfg.cluster.name
  state_bucket_name     = "<UNIQUE_PREFIX>-k8s-tfstate"
  github_repository     = "<OWNER>/homelab-site"
  ssm_prefix            = local.cfg.aws.ssmPrefix
  managed_bucket_prefix = "<UNIQUE_PREFIX>-k8s-"
}

# Migrating from the old layout (resources in the terraform/bootstrap root)? Uncomment:
# moved {
#   from = aws_s3_bucket.state
#   to   = module.bootstrap.aws_s3_bucket.state
# }

output "bootstrap" {
  value = module.bootstrap
}
