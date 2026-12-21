# Token da Cloudflare: lido de <ssmPrefix>/terraform/cloudflare-api-token como
# valor ephemeral (não vai para o state nem para o plan). Permissões mínimas:
#   Account: Cloudflare Tunnel Edit, Access: Apps and Policies Edit
#   Zone (só o domínio): DNS Write
locals {
  cfg = yamldecode(file("${path.module}/../../cluster-config.yaml"))
}

terraform {
  required_version = ">= 1.10"
  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.0"
    }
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
    key          = "k8s-homelab/cloudflare.tfstate"
    use_lockfile = true
  }
}

provider "cloudflare" {
  api_token = ephemeral.aws_ssm_parameter.cloudflare_api_token.value
}

provider "aws" {
  region = local.cfg.aws.region
}

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

ephemeral "aws_ssm_parameter" "cloudflare_api_token" {
  arn = "arn:${data.aws_partition.current.partition}:ssm:${local.cfg.aws.region}:${data.aws_caller_identity.current.account_id}:parameter${local.cfg.aws.ssmPrefix}/terraform/cloudflare-api-token"
}

data "aws_kms_alias" "cluster" {
  name = "alias/${local.cfg.cluster.name}"
}

module "cloudflare" {
  source = "git::https://github.com/<OWNER>/k8s-homelab.git//terraform/modules/cloudflare-tunnel?ref=main"

  account_id                 = local.cfg.cloudflare.accountId
  zone_id                    = local.cfg.cloudflare.zoneId
  domain                     = local.cfg.cluster.domain
  tunnel_name                = local.cfg.cloudflare.tunnelName
  hostnames                  = local.cfg.cloudflare.hostnames
  access_emails              = local.cfg.cloudflare.accessEmails
  tunnel_token_ssm_parameter = "${local.cfg.aws.ssmPrefix}/cloudflared/tunnel-token"
  kms_key_arn                = data.aws_kms_alias.cluster.target_key_arn
}

output "cloudflare" {
  value = module.cloudflare
}
