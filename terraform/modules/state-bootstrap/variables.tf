variable "name_prefix" {
  description = "Prefixo dos recursos IAM/KMS (ex.: k8s-homelab)"
  type        = string
}

variable "state_bucket_name" {
  description = "Nome do bucket S3 do state (globalmente único)"
  type        = string
}

variable "github_repository" {
  description = "Repo (owner/name) do SITE, onde rodam os workflows de Terraform"
  type        = string
}

variable "github_environment" {
  description = "Environment do GitHub exigido para o apply (proteção/aprovação manual)"
  type        = string
  default     = "production"
}

variable "ssm_prefix" {
  description = "Prefixo dos parâmetros SSM do cluster (ex.: /k8s-homelab)"
  type        = string
}

variable "managed_bucket_prefix" {
  description = "Prefixo dos buckets que o stack aws gerencia (OIDC, backup do etcd); limita o escopo da role de apply"
  type        = string
}
