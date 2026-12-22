# Per-node uptime monitoring.
#
# For each pollos box, and the Raspberry Pi "nas" that runs the homelab apps: a
# remotely-managed Cloudflare Tunnel whose ingress is this config
# (http_status:200), a proxied DNS record, and a BetterStack monitor that polls
# the resulting URL. The box itself only runs a connector with the per-tunnel
# token exported below (zero account privilege on the box).
#
# Every host runs it via setup/003-monitoring.sh, as cloudflared-health.service,
# next to whatever else runs cloudflared there (nas: its main tunnel).
#
# Flow:  box --(outbound tunnel)--> Cloudflare --(serves 200)--> BetterStack poll
# Endpoint per node:  https://<node>-health.pollos.cz

locals {
  # nas is to be renamed hank. The name keys every resource here, so the rename
  # replaces its tunnel, DNS record and monitor: the box needs a new token, and
  # the status badge a new id.
  monitor_nodes = toset(["gus", "mike", "walter", "jesse", "saul", "nas"])

  # Name on the BetterStack dashboard and the public status page. nas is not a
  # pollos box, so it goes by its own name.
  monitor_node_names = { for n in local.monitor_nodes : n => n == "nas" ? n : "pollos ${n}" }

  # Nodes whose monitor is created paused: the tunnel token only exists after
  # the apply that creates the tunnel, so a new node cannot have its connector
  # running yet and would alert on the first poll. Take a node out of this set
  # once its connector is up. Unpause here, not in the BetterStack UI: the next
  # apply would pause it again.
  paused_nodes = toset([])
  # single label under the zone (gus-health.pollos.cz) so Universal SSL's
  # *.pollos.cz cert covers it — a nested *.health.pollos.cz would not.
  zone_domain = "pollos.cz"

  # The one daily window every monitor reads, nodes and apps alike, so they cannot
  # disagree. In UTC because the router reboots at 03:00 UTC and ignores daylight
  # saving; Forgejo's backup stops git from 03:00 UTC too (forgejo/Makefile) and
  # takes longer as the repos grow, hence the end at 03:40.
  maintenance = {
    from = "02:55:00"
    to   = "03:40:00"
    days = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    # A Rails ActiveSupport::TimeZone name ("Prague"), not an IANA id; see
    # https://betterstack.com/docs/uptime/api/create-a-new-monitor/
    timezone = "UTC"
  }
}

# One tunnel per box → each node is up/down independently. config_src
# "cloudflare" keeps ingress here in Terraform (box runs token-based).
resource "cloudflare_zero_trust_tunnel_cloudflared" "health" {
  for_each   = local.monitor_nodes
  account_id = var.cloudflare_account_id
  name       = "health-${each.key}"
  config_src = "cloudflare"
}

# cloudflared answers 200 itself — no backend service to run or crash.
resource "cloudflare_zero_trust_tunnel_cloudflared_config" "health" {
  for_each   = local.monitor_nodes
  account_id = var.cloudflare_account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.health[each.key].id

  config = {
    ingress = [{
      service = "http_status:200"
    }]
  }
}

# <node>-health.pollos.cz  →  this tunnel (proxied / orange-cloud).
resource "cloudflare_dns_record" "health" {
  for_each = local.monitor_nodes
  zone_id  = var.cloudflare_zone_id
  name     = "${each.key}-health.${local.zone_domain}"
  type     = "CNAME"
  content  = "${cloudflare_zero_trust_tunnel_cloudflared.health[each.key].id}.cfargotunnel.com"
  proxied  = true
  ttl      = 1
}

# Public BetterStack status page at status.pollos.cz. DNS-only (grey cloud):
# BetterStack issues the TLS cert for the custom domain, so it must NOT be proxied.
resource "cloudflare_dns_record" "status_page" {
  zone_id = var.cloudflare_zone_id
  name    = "status.${local.zone_domain}"
  type    = "CNAME"
  content = "statuspage.betteruptime.com"
  proxied = false
  ttl     = 1
}

# Per-tunnel connector token — the only secret each box needs.
data "cloudflare_zero_trust_tunnel_cloudflared_token" "health" {
  for_each   = local.monitor_nodes
  account_id = var.cloudflare_account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.health[each.key].id
}

# Group all node monitors under "pollos" in the BetterStack dashboard.
resource "betteruptime_monitor_group" "pollos" {
  name = "pollos"
}

# BetterStack polls each endpoint; monitor_type "status" expects a 2XX.
resource "betteruptime_monitor" "health" {
  for_each           = local.monitor_nodes
  url                = "https://${each.key}-health.${local.zone_domain}"
  monitor_type       = "status"
  pronounceable_name = local.monitor_node_names[each.key]
  monitor_group_id   = tonumber(betteruptime_monitor_group.pollos.id)
  check_frequency    = 180 # seconds (3 min)
  regions            = ["eu"]
  paused             = contains(local.paused_nodes, each.key)

  # The shared daily window, local.maintenance above.
  maintenance_from     = local.maintenance.from
  maintenance_to       = local.maintenance.to
  maintenance_timezone = local.maintenance.timezone
  maintenance_days     = local.maintenance.days
}

output "health_tunnel_tokens" {
  description = "Per-node cloudflared connector tokens for the health tunnels."
  sensitive   = true
  value = {
    for n in local.monitor_nodes : n => data.cloudflare_zero_trust_tunnel_cloudflared_token.health[n].token
  }
}

# The telemetry stack on the Pi (../../telemetry) is reachable only over the
# tailnet, so it cannot be polled: it pings this instead, while it is healthy
# (../../telemetry/heartbeat.sh), and silence raises the alert.
resource "betteruptime_heartbeat" "telemetry" {
  name   = "nas telemetry"
  period = 300
  grace  = 300
  email  = true

  maintenance_from     = local.maintenance.from
  maintenance_to       = local.maintenance.to
  maintenance_timezone = local.maintenance.timezone
  maintenance_days     = local.maintenance.days
}

# Anyone holding the URL can keep the heartbeat green, so it is a secret.
output "telemetry_heartbeat_url" {
  value     = betteruptime_heartbeat.telemetry.url
  sensitive = true
}

# The storage alerts of the telemetry stack (../../telemetry/prometheus/rules):
# heartbeat.sh pings this while none fires and sends /fail with their summaries
# when some do. A heartbeat, because the free plan refuses Grafana integrations.
# The same maintenance window as the liveness heartbeat above: the router's
# nightly reboot cuts the Pi off, and a firing alert is sent again after it.
resource "betteruptime_heartbeat" "telemetry_alerts" {
  name   = "nas telemetry alerts"
  period = 300
  grace  = 300
  email  = true
  push   = false

  maintenance_from     = local.maintenance.from
  maintenance_to       = local.maintenance.to
  maintenance_timezone = local.maintenance.timezone
  maintenance_days     = local.maintenance.days
}

# Anyone holding the URL can keep the alerts quiet, so it is a secret.
output "telemetry_alerts_heartbeat_url" {
  value     = betteruptime_heartbeat.telemetry_alerts.url
  sensitive = true
}
