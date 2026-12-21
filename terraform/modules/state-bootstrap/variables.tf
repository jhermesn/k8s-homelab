variable "name_prefix" {
  description = "IAM/KMS resource prefix (for example, k8s-homelab)"
  type        = string
}

variable "state_bucket_name" {
  description = "S3 state bucket name (globally unique)"
  type        = string
}

variable "github_repository" {
  description = "Site repository (owner/name) that runs the Terraform workflows"
  type        = string
}

variable "create_github_oidc_provider" {
  description = "Create the GitHub Actions OIDC provider; set false when the AWS account already has one"
  type        = bool
  default     = true
}

variable "github_environment" {
  description = "GitHub environment required for apply (protection and manual approval)"
  type        = string
  default     = "production"
}

variable "ssm_prefix" {
  description = "Cluster SSM parameter prefix (for example, /k8s-homelab)"
  type        = string
}

variable "managed_bucket_prefix" {
  description = "Prefix for buckets managed by the aws stack (OIDC and etcd backup); limits the apply role scope"
  type        = string
}
