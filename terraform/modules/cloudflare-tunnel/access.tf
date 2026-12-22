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

# The most specific Access application wins, so this one opens a hostname that a
# wildcard application (*.<domain>) would otherwise put behind the login.
resource "cloudflare_zero_trust_access_policy" "everyone" {
  count      = anytrue([for h in var.hostnames : h.public]) ? 1 : 0
  account_id = var.account_id
  name       = "${var.tunnel_name}-everyone"
  decision   = "bypass"
  include    = [{ everyone = {} }]
}

resource "cloudflare_zero_trust_access_application" "public" {
  for_each             = { for k, v in var.hostnames : k => v if v.public }
  account_id           = var.account_id
  name                 = "${var.tunnel_name}-${each.key}"
  type                 = "self_hosted"
  domain               = "${each.key}.${var.domain}"
  app_launcher_visible = false

  policies = [{
    id         = cloudflare_zero_trust_access_policy.everyone[0].id
    precedence = 1
  }]
}
