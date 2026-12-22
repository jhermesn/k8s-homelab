variable "account_id" {
  description = "Cloudflare account ID"
  type        = string
}

variable "zone_id" {
  description = "Cloudflare zone ID for the domain"
  type        = string
}

variable "domain" {
  description = "Zone domain (for example, example.com)"
  type        = string
}

variable "tunnel_name" {
  description = "Cloudflare Tunnel name"
  type        = string
}

variable "origin_service" {
  description = "Destination for cloudflared traffic (Cilium Gateway using hostNetwork on the node)"
  type        = string
  default     = "http://127.0.0.1:8080"
}

variable "hostnames" {
  description = "Subdomains published through the tunnel; access=true requires Zero Trust Access login, public=true skips a wildcard Access application of the zone"
  type = map(object({
    access = bool
    public = optional(bool, false)
  }))

  validation {
    condition     = alltrue([for h in var.hostnames : !(h.access && h.public)])
    error_message = "A hostname cannot set both access and public."
  }
}

variable "private_hostnames" {
  description = "Subdomains that resolve to private_address, for apps reachable only over Tailscale"
  type        = set(string)
  default     = []
}

variable "private_address" {
  description = "Tailscale IPv4 of the node, for private_hostnames"
  type        = string
  default     = null
}

variable "access_emails" {
  description = "Email addresses authorized by Zero Trust Access"
  type        = list(string)
  sensitive   = true # Prevent exposure in plan logs for a public repository.
}

variable "access_session_duration" {
  description = "Access session duration"
  type        = string
  default     = "24h"
}

variable "tunnel_token_ssm_parameter" {
  description = "SSM parameter name for the tunnel token (read by ESO)"
  type        = string
}

variable "kms_key_arn" {
  description = "CMK for the SecureString parameter"
  type        = string
}
