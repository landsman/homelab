# ---------------------------------------------------------------------------
# Zone identity records — the ones no other system recreates.
#
# Deliberately NOT here: the Tunnel CNAMEs (cloudflared owns them), the
# apex/wildcard A + AAAA (they would name the origin IP) and yt (it names the
# tailnet). Terraform ignores records it doesn't declare.
#
# These already exist in the zone; imports.tf takes them over.
# ---------------------------------------------------------------------------

locals {
  # host => priority (Google Workspace)
  mx = {
    "aspmx.l.google.com"      = 1
    "alt1.aspmx.l.google.com" = 5
    "alt2.aspmx.l.google.com" = 5
    "aspmx2.googlemail.com"   = 10
    "aspmx3.googlemail.com"   = 10
    "aspmx4.googlemail.com"   = 10
    "aspmx5.googlemail.com"   = 10
  }
}

resource "cloudflare_dns_record" "mx" {
  for_each = local.mx

  zone_id  = var.cloudflare_zone_id
  name     = "insuit.cz"
  type     = "MX"
  content  = each.key
  priority = each.value
  ttl      = 1
}

resource "cloudflare_dns_record" "google_site_verification" {
  zone_id = var.cloudflare_zone_id
  name    = "insuit.cz"
  type    = "TXT"
  content = "\"google-site-verification=T5uTZtE3bIHz4sjqYsFAX-WqKQoOOIZJqy9ukv1ky5A\""
  ttl     = 1
}

resource "cloudflare_dns_record" "github_pages_challenge" {
  zone_id = var.cloudflare_zone_id
  name    = "_github-pages-challenge-landsman.insuit.cz"
  type    = "TXT"
  content = "\"e9ede38a78b41f517f450a444a3e49\""
  ttl     = 1
}

resource "cloudflare_dns_record" "www" {
  zone_id = var.cloudflare_zone_id
  name    = "www.insuit.cz"
  type    = "CNAME"
  content = "${cloudflare_pages_project.site.name}.pages.dev"
  proxied = true
  ttl     = 1
}

# A GitHub Pages site, from a repo of its own.
resource "cloudflare_dns_record" "music" {
  zone_id = var.cloudflare_zone_id
  name    = "music.insuit.cz"
  type    = "CNAME"
  content = "landsman.github.io"
  proxied = true
  ttl     = 1
  comment = "github pages"
}
