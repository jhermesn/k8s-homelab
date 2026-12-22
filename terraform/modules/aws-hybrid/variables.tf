variable "cluster_name" {
  description = "Cluster name; prefix for IAM roles and cluster-autoscaler tags"
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes version (for example, 1.36.8) installed on Spot workers"
  type        = string
}

variable "api_endpoint" {
  description = "API server host reachable by workers over the tailnet (Tailscale 100.x IP), without a port"
  type        = string
}

variable "ssm_prefix" {
  description = "SSM parameter prefix (for example, /k8s-homelab)"
  type        = string
}

variable "kms_key_arn" {
  description = "CMK for SecureString parameters and the backup bucket (state-bootstrap output)"
  type        = string
}

variable "oidc_bucket_name" {
  description = "Public bucket containing the kube-apiserver OIDC discovery documents (two objects only)"
  type        = string
}

variable "etcd_backup_bucket_name" {
  description = "Private bucket for etcd snapshots"
  type        = string
}

variable "volume_backup_bucket_name" {
  description = "Private bucket for the restic repository with the application volumes"
  type        = string
}

variable "etcd_backup_retention_days" {
  description = "Snapshot retention period in days"
  type        = number
  default     = 14
}

variable "spot_workers" {
  description = "On-demand Spot workers (ASG scaled by cluster-autoscaler)"
  type = object({
    enabled         = bool
    instance_types  = list(string)
    max_size        = number
    root_volume_gib = number
  })
}

variable "dual_stack" {
  description = "Register the tailnet IPv6 address as an additional node-ip"
  type        = bool
  default     = true
}

variable "tailscale_advertise_tags" {
  description = "Tailscale ACL tags advertised by workers (required with an OAuth client secret)"
  type        = string
  default     = "tag:k8s-worker"
}
