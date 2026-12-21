# Zero Trust Access protects administrative UIs (Argo CD, Hubble, Prometheus, etc.)
# with email login (OTP) before requests reach the cluster.
resource "cloudflare_zero_trust_access_policy" "owners" {
  account_id       = var.account_id
  name             = "${var.tunnel_name}-owners"
  decision         = "allow"
  session_duration = var.access_session_duration
  include          = [for e in var.access_emails : { email = { email = e } }]
}

resource "cloudflare_zero_trust_access_application" "this" {
  for_each                   = { for k, v in var.hostnames : k => v if v.access }
  account_id                 = var.account_id
  name                       = "${var.tunnel_name}-${each.key}"
  type                       = "self_hosted"
  domain                     = "${each.key}.${var.domain}"
  session_duration           = var.access_session_duration
  app_launcher_visible       = true
  http_only_cookie_attribute = true
  same_site_cookie_attribute = "lax"

  policies = [{
    id         = cloudflare_zero_trust_access_policy.owners.id
    precedence = 1
  }]
}
