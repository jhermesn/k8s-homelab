variable "account_id" {
  description = "Cloudflare account ID"
  type        = string
}

variable "zone_id" {
  description = "Cloudflare zone ID do domínio"
  type        = string
}

variable "domain" {
  description = "Domínio da zona (ex.: example.com)"
  type        = string
}

variable "tunnel_name" {
  description = "Nome do Cloudflare Tunnel"
  type        = string
}

variable "origin_service" {
  description = "Para onde o cloudflared encaminha (Cilium Gateway em hostNetwork no nó)"
  type        = string
  default     = "http://127.0.0.1:8080"
}

variable "hostnames" {
  description = "Subdomínios publicados no tunnel; access=true exige login no Zero Trust Access"
  type = map(object({
    access = bool
  }))
}

variable "access_emails" {
  description = "E-mails autorizados no Zero Trust Access"
  type        = list(string)
  sensitive   = true # logs de plan de repo público
}

variable "access_session_duration" {
  description = "Duração da sessão do Access"
  type        = string
  default     = "24h"
}

variable "tunnel_token_ssm_parameter" {
  description = "Nome do parâmetro SSM que recebe o token do tunnel (lido pelo ESO)"
  type        = string
}

variable "kms_key_arn" {
  description = "CMK do SecureString"
  type        = string
}
