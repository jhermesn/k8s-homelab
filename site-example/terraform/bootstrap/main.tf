# Uma vez, com credenciais de admin locais (SSO). State LOCAL de propósito:
# cria o bucket que os outros stacks usam como backend.
#   terraform init && terraform apply
# Guarde o terraform.tfstate deste diretório fora do Git (ex.: cofre de senhas).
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

# Migrando do layout antigo (terraform/bootstrap com recursos na raiz)? Descomente:
# moved {
#   from = aws_s3_bucket.state
#   to   = module.bootstrap.aws_s3_bucket.state
# }

output "bootstrap" {
  value = module.bootstrap
}
