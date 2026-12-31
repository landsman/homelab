# One-time: the records in dns.tf already exist in the zone, so the first apply
# takes them over instead of creating them again. One it cannot find fails the
# plan. Delete this file right after that apply: until then a record changed or
# deleted by hand, or a CAA record in the zone, fails every apply
# (cloudflare/terraform-provider-cloudflare#7004).
data "cloudflare_dns_records" "zone" {
  zone_id = var.cloudflare_zone_id
}

locals {
  # "<type> <name> <content>" => id. TXT content comes with or without its quotes.
  record_ids = {
    for r in data.cloudflare_dns_records.zone.result :
    "${r.type} ${r.name} ${trim(r.content, "\"")}" => r.id...
    if contains(["CNAME", "MX", "TXT"], r.type)
  }
}

import {
  for_each = local.mx
  to       = cloudflare_dns_record.mx[each.key]
  id       = "${var.cloudflare_zone_id}/${one(local.record_ids["MX insuit.cz ${each.key}"])}"
}

import {
  to = cloudflare_dns_record.google_site_verification
  id = "${var.cloudflare_zone_id}/${one(local.record_ids["TXT insuit.cz google-site-verification=T5uTZtE3bIHz4sjqYsFAX-WqKQoOOIZJqy9ukv1ky5A"])}"
}

import {
  to = cloudflare_dns_record.github_pages_challenge
  id = "${var.cloudflare_zone_id}/${one(local.record_ids["TXT _github-pages-challenge-landsman.insuit.cz e9ede38a78b41f517f450a444a3e49"])}"
}

import {
  to = cloudflare_dns_record.www
  id = "${var.cloudflare_zone_id}/${one(local.record_ids["CNAME www.insuit.cz insuit-cz.pages.dev"])}"
}

import {
  to = cloudflare_dns_record.music
  id = "${var.cloudflare_zone_id}/${one(local.record_ids["CNAME music.insuit.cz landsman.github.io"])}"
}
