# Remotely managed tunnel: ingress configuration is stored in Cloudflare here;
# cloudflared in the cluster needs only the token. No credentials.json, ConfigMap,
# or manual `cloudflared tunnel create` command is needed.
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
      [{ service = "http_status:404" }] # Required catch-all.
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
  ttl      = 1 # Automatic (required when proxied).
  comment  = "Managed by Terraform (tunnel ${var.tunnel_name})"
}

# Not proxied and not in the tunnel: the address answers only inside the tailnet.
resource "cloudflare_dns_record" "private" {
  for_each = var.private_hostnames
  zone_id  = var.zone_id
  name     = "${each.value}.${var.domain}"
  type     = "A"
  content  = var.private_address
  proxied  = false
  ttl      = 300
  comment  = "Managed by Terraform (Tailscale only)"
}

data "cloudflare_zero_trust_tunnel_cloudflared_token" "this" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.this.id
}

# Token flows through SSM and External Secrets to a cloudflared Secret.
resource "aws_ssm_parameter" "tunnel_token" {
  name        = var.tunnel_token_ssm_parameter
  description = "Cloudflare Tunnel token for ${var.tunnel_name}"
  type        = "SecureString"
  value       = data.cloudflare_zero_trust_tunnel_cloudflared_token.this.token
  key_id      = var.kms_key_arn
}
