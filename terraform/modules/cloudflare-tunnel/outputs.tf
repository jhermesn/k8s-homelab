output "tunnel_id" {
  description = "Tunnel ID"
  value       = cloudflare_zero_trust_tunnel_cloudflared.this.id
}

output "public_hostnames" {
  description = "Published FQDNs"
  value       = [for r in cloudflare_dns_record.this : r.name]
}

output "access_audiences" {
  description = "Audience tag of each hostname behind Access, for apps that check the Access token themselves"
  value       = { for k, app in cloudflare_zero_trust_access_application.this : k => app.aud }
}
