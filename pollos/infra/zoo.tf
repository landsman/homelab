# The zoo backend on one pollos box: a public hostname through a Cloudflare Tunnel, an edge rate limit, a bucket
# for encrypted database dumps, and the monitors that say it works. The stack itself is in landsman/zoo (deploy/);
# the box is set up by zoo/ in this repo.
#
# Merging this applies it (pollos-deploy.yml). Read ../../zoo/README.md for the order.

locals {
  # Provisional: the product's own domain is not chosen. The app reads its base URL from configuration, so
  # moving is this one line, a new record and a release.
  zoo_host = "zoo-api.${local.zone_domain}"

  # Only these paths reach the app through the tunnel. Swagger, /admin and every other actuator path do not.
  # The first match wins; the last rule answers 404 for everything else.
  zoo_ingress = [
    { path = "^/v1/", service = "http://app:8080" },
    { path = "^/actuator/health/readiness$", service = "http://app:8080" },
  ]
}

# Remotely managed: ingress lives here, the box holds only the connector token.
resource "cloudflare_zero_trust_tunnel_cloudflared" "zoo" {
  account_id = var.cloudflare_account_id
  name       = "zoo-api"
  config_src = "cloudflare"
}

resource "cloudflare_zero_trust_tunnel_cloudflared_config" "zoo" {
  account_id = var.cloudflare_account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.zoo.id

  config = {
    ingress = concat(
      [for r in local.zoo_ingress : {
        hostname = local.zoo_host
        path     = r.path
        service  = r.service
      }],
      [{ service = "http_status:404" }],
    )
  }
}

resource "cloudflare_dns_record" "zoo" {
  zone_id = var.cloudflare_zone_id
  name    = local.zoo_host
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.zoo.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
}

data "cloudflare_zero_trust_tunnel_cloudflared_token" "zoo" {
  account_id = var.cloudflare_account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.zoo.id
}

# The Free plan allows one rate limiting rule per zone, counted per address over 10 seconds, and the address
# characteristic must be paired with the colo. Phones on one carrier share an address, so the number is generous:
# it stops a loop, not a crawler. A zone has one such ruleset: if this fails with "already exists", import the
# one the dashboard made (terraform import) and keep its other rules in this list.
resource "cloudflare_ruleset" "zoo_rate_limit" {
  zone_id     = var.cloudflare_zone_id
  name        = "zoo api rate limit"
  description = "One loop must not take the box down"
  kind        = "zone"
  phase       = "http_ratelimit"

  rules = [{
    description = "zoo api per address"
    action      = "block"
    enabled     = true
    expression  = "(http.host eq \"${local.zoo_host}\")"
    ratelimit = {
      characteristics     = ["cf.colo.id", "ip.src"]
      period              = 10
      requests_per_period = 300
      mitigation_timeout  = 10
    }
  }]
}

# Encrypted dumps. EU jurisdiction: the dumps hold health data about people's animals and their owners' addresses.
# The credentials the box writes with are an R2 API token made by hand (Object Read and Write, this bucket only),
# see ../../zoo/README.md: a Terraform token cannot be used for that, and the box must not hold one that could delete
# the bucket.
resource "cloudflare_r2_bucket" "zoo_backups" {
  account_id   = var.cloudflare_account_id
  name         = "zoo-backups"
  jurisdiction = "eu"
}

resource "cloudflare_r2_bucket_lifecycle" "zoo_backups" {
  account_id   = var.cloudflare_account_id
  bucket_name  = cloudflare_r2_bucket.zoo_backups.name
  jurisdiction = "eu"

  rules = [
    {
      id      = "daily-35-days"
      enabled = true
      conditions = {
        prefix = "daily/"
      }
      delete_objects_transition = {
        condition = {
          type    = "Age"
          max_age = 35 * 24 * 3600
        }
      }
    },
    {
      id      = "monthly-1-year"
      enabled = true
      conditions = {
        prefix = "monthly/"
      }
      delete_objects_transition = {
        condition = {
          type    = "Age"
          max_age = 366 * 24 * 3600
        }
      }
    },
  ]
}

# The public readiness answer, through Cloudflare, the tunnel, the app and the database in one hop. Two failed
# checks before it alerts, so a deploy's 20 to 60 seconds of 502 does not page. The count of monitors is capped
# on the free plan (see CAVEATS.md); this is one of them.
resource "betteruptime_monitor" "zoo" {
  url                 = "https://${local.zoo_host}/actuator/health/readiness"
  monitor_type        = "keyword"
  required_keyword    = "UP"
  pronounceable_name  = "zoo api"
  monitor_group_id    = tonumber(betteruptime_monitor_group.pollos.id)
  check_frequency     = 60
  confirmation_period = 120
  regions             = ["eu"]

  maintenance_from     = local.maintenance.from
  maintenance_to       = local.maintenance.to
  maintenance_timezone = local.maintenance.timezone
  maintenance_days     = local.maintenance.days
}

# A missing ping is the alarm: the backup pings only after the copy succeeded, the drill reminder once a month.
resource "betteruptime_heartbeat" "zoo_backup" {
  name   = "zoo backup"
  period = 26 * 3600
  grace  = 2 * 3600
  email  = true
}

resource "betteruptime_heartbeat" "zoo_restore_drill" {
  name   = "zoo restore drill"
  period = 35 * 24 * 3600
  grace  = 7 * 24 * 3600
  email  = true
}

output "zoo_tunnel_token" {
  description = "The zoo tunnel's connector token, for the box's secrets/tunnel_token (zoo/README.md)."
  sensitive   = true
  value       = data.cloudflare_zero_trust_tunnel_cloudflared_token.zoo.token
}

output "zoo_heartbeat_urls" {
  description = "The URLs the backup and the drill ping, for the box's .env and the drill (zoo/README.md)."
  sensitive   = true
  value = {
    backup        = betteruptime_heartbeat.zoo_backup.url
    restore_drill = betteruptime_heartbeat.zoo_restore_drill.url
  }
}
