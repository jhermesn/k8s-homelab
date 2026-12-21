output "tunnel_id" {
  description = "ID do tunnel"
  value       = cloudflare_zero_trust_tunnel_cloudflared.this.id
}

output "public_hostnames" {
  description = "FQDNs publicados"
  value       = [for r in cloudflare_dns_record.this : r.name]
}
