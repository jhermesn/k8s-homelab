# Tunnel "remotely-managed": a config de ingress vive na Cloudflare (aqui),
# o cloudflared no cluster só precisa do token. Sem credentials.json, sem
# ConfigMap, sem `cloudflared tunnel create` manual.
resource "random_bytes" "tunnel_secret" {
  length = 32
}

resource "cloudflare_zero_trust_tunnel_cloudflared" "this" {
  account_id    = var.account_id
  name          = var.tunnel_name
  config_src    = "cloudflare"
  tunnel_secret = random_bytes.tunnel_secret.base64
}

resource "cloudflare_zero_trust_tunnel_cloudflared_config" "this" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.this.id

  config = {
    ingress = concat(
      [for name, _ in var.hostnames : {
        hostname = "${name}.${var.domain}"
        service  = var.origin_service
      }],
      [{ service = "http_status:404" }] # catch-all obrigatório
    )
  }
}

resource "cloudflare_dns_record" "this" {
  for_each = var.hostnames
  zone_id  = var.zone_id
  name     = "${each.key}.${var.domain}"
  type     = "CNAME"
  content  = "${cloudflare_zero_trust_tunnel_cloudflared.this.id}.cfargotunnel.com"
  proxied  = true
  ttl      = 1 # automático (obrigatório com proxied)
  comment  = "Managed by Terraform (tunnel ${var.tunnel_name})"
}

data "cloudflare_zero_trust_tunnel_cloudflared_token" "this" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.this.id
}

# Token -> SSM -> External Secrets -> Secret do cloudflared.
resource "aws_ssm_parameter" "tunnel_token" {
  name        = var.tunnel_token_ssm_parameter
  description = "Token do Cloudflare Tunnel ${var.tunnel_name}"
  type        = "SecureString"
  value       = data.cloudflare_zero_trust_tunnel_cloudflared_token.this.token
  key_id      = var.kms_key_arn
}
