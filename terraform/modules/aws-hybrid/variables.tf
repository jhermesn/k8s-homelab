variable "cluster_name" {
  description = "Nome do cluster; prefixo de roles IAM e tags do cluster-autoscaler"
  type        = string
}

variable "kubernetes_version" {
  description = "Versão do Kubernetes (ex.: 1.36.8) instalada nos workers Spot"
  type        = string
}

variable "api_endpoint" {
  description = "Host do API server alcançável pelos workers via tailnet (MagicDNS ou IP 100.x), sem porta"
  type        = string
}

variable "ssm_prefix" {
  description = "Prefixo dos parâmetros SSM (ex.: /k8s-homelab)"
  type        = string
}

variable "kms_key_arn" {
  description = "CMK dos SecureString e do bucket de backup (output do state-bootstrap)"
  type        = string
}

variable "oidc_bucket_name" {
  description = "Bucket público (só 2 objetos) com o discovery OIDC do kube-apiserver"
  type        = string
}

variable "etcd_backup_bucket_name" {
  description = "Bucket privado dos snapshots do etcd"
  type        = string
}

variable "etcd_backup_retention_days" {
  description = "Dias de retenção dos snapshots"
  type        = number
  default     = 14
}

variable "spot_workers" {
  description = "Workers Spot sob demanda (ASG escalado pelo cluster-autoscaler)"
  type = object({
    enabled         = bool
    instance_types  = list(string)
    max_size        = number
    root_volume_gib = number
  })
}

variable "dual_stack" {
  description = "Registrar o IPv6 da tailnet como node-ip adicional"
  type        = bool
  default     = true
}

variable "tailscale_advertise_tags" {
  description = "Tags ACL da Tailscale anunciadas pelos workers (obrigatório com OAuth client secret)"
  type        = string
  default     = "tag:k8s-worker"
}
