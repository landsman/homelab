# Tailnet ACL — source of truth for tag ownership and access rules.
#
# `tag:pollos` must be declared here in tagOwners before any node or auth key
# may use it; this is the only place a tag "exists". Applying this resource
# takes ownership of the whole tailnet policy file (overwrite_existing_content),
# so keep every rule your tailnet needs in here.
#
# The acls block lets my own devices reach everything. The tagged boxes reach
# each other, and the Pi on 443 only: the runner fetches mirrored actions and
# images there (../../forgejo-runner/linux). They reach neither tag:forgejo-mcp nor
# tag:authelia: both ask for a login, but jesse runs arbitrary CI jobs, and a
# login page it cannot reach is one it cannot attack. That is why each is a node
# of its own and not a path on the Pi's 443: an ACL cannot tell `tailscale
# serve` paths apart. Drawn, with the reason for each rule: TAILNET.md.
resource "tailscale_acl" "this" {
  overwrite_existing_content = true

  acl = jsonencode({
    tagOwners = {
      # tag:terraform is the OAuth client's own identity (provider in main.tf).
      # It must own tag:pollos so the provider can mint the tag:pollos enrollment
      # key below. The boxes carry tag:pollos but are NOT owners, so a box can't
      # mint new tag:pollos keys — only the Terraform automation can.
      "tag:terraform"   = ["autogroup:admin"]
      "tag:pollos"      = ["autogroup:admin", "tag:terraform"]
      "tag:forgejo-mcp" = ["autogroup:admin", "tag:terraform"]
      "tag:authelia"    = ["autogroup:admin", "tag:terraform"]
      # The NAS, tagged only because a Tailscale Service is hosted by a tagged device and never by a user's.
      "tag:nas" = ["autogroup:admin"]
      # zoo's box, beside its tag:pollos: the one tag that reaches the telemetry intake (svc:zoo-intake)
      "tag:zoo" = ["autogroup:admin", "tag:terraform"]
    }

    acls = [
      {
        # Every device I own — Macs, phones, Apple TVs. `*:*` also covers
        # autogroup:internet, so the exit nodes keep working.
        action = "accept"
        src    = ["autogroup:member"]
        dst    = ["*:*"]
      },
      {
        action = "accept"
        src    = ["tag:pollos"]
        dst    = ["tag:pollos:*", "tag:nas:443"]
      },
      {
        # The Pi, tagged and so no member any more, keeps what it had: Forgejo on it
        # checks forgejo-mcp's issuer when an integration is created, among others.
        action = "accept"
        src    = ["tag:nas"]
        dst    = ["*:*"]
      },
      {
        # forgejo-mcp fetches Authelia's discovery document and key set. Nothing
        # else is tagged to reach Authelia; my devices sign in through the rule above.
        action = "accept"
        src    = ["tag:forgejo-mcp"]
        dst    = ["tag:authelia:443"]
      },
    ]

    # Tailscale Services (tailscale_service below): a name and a tailnet address of their own, served by a box. A box
    # tagged tag:pollos may host these without an admin approving each one. The docs do not say whether the allow-all
    # rule above reaches a svc: destination, so each service gets a grant of its own.
    autoApprovers = {
      services = { for name, service in local.tailnet_services : "svc:${name}" => service.hosts }
    }

    grants = [for name, service in local.tailnet_services : {
      src = service.reach
      dst = ["svc:${name}"]
      ip  = [for port in service.ports : tostring(port)]
    }]

    # Tailscale SSH — only takes effect on nodes started with
    # `tailscale up --ssh` (TS_SSH=1). Harmless otherwise.
    #
    # src is autogroup:admin, not autogroup:member: SSH here grants root, so
    # don't hand it to every device on the tailnet (other people's phones, an
    # untrusted node). The general acls block above stays permissive on purpose
    # — this narrows only the root-shell path.
    ssh = [
      {
        action = "accept"
        src    = ["autogroup:admin"]
        dst    = ["tag:pollos"]
        users  = ["ansible", "root"]
      },
    ]
  })
}

# Tailscale Services, one entry each: the service, which boxes may host it without an admin approving them, and who
# may reach it on which ports. The policy above and tailscale_service below are both built from this map, so a
# service is added or removed here and nowhere else. A box still advertises it itself, with
# `tailscale serve --service=svc:<name>`, from whatever deploys the thing behind it.
locals {
  tailnet_services = {
    # A deploy console on a pollos box, on https://deploy.<tailnet>/ instead of the box's name and a port.
    deploy = {
      comment = "Deploy console on a pollos box"
      ports   = [443]
      hosts   = ["tag:pollos"]
      # Admins only: the page shows what runs and starts deploys. Every member was the first draft, and a member
      # can be someone else's device.
      reach = ["autogroup:admin"]
    }
    # Swarmpit, the swarm's web UI on a pollos box, on https://swarmpit.<tailnet>/ instead of the box's own name.
    swarmpit = {
      comment = "Swarmpit on a pollos box"
      ports   = [443]
      hosts   = ["tag:pollos"]
      reach   = ["autogroup:admin"]
    }
    # A web UI over the Garage object store on a pollos box, on https://garage.<tailnet>/.
    garage = {
      comment = "Garage web UI on a pollos box"
      ports   = [443]
      hosts   = ["tag:pollos"]
      # Admins only: signed in, it can delete buckets and keys.
      reach = ["autogroup:admin"]
    }
    # A Mailpit catching a dev stack's test mail on a pollos box, on https://mailpit.<tailnet>/.
    mailpit = {
      comment = "Test mail on a pollos box"
      ports   = [443]
      hosts   = ["tag:pollos"]
      # Admins only: the mail carries sign-in links of test accounts. A CI runner that has to read it gets added
      # here when one does.
      reach = ["autogroup:admin"]
    }
    # MeTube on the NAS, on https://yt-archive.<tailnet>/ instead of a path under the NAS's name.
    yt-archive = {
      comment = "MeTube on the NAS"
      ports   = [443]
      hosts   = ["tag:nas"]
      # Every member, as the path on the NAS reached before; it downloads videos, it deploys nothing.
      reach = ["autogroup:member"]
    }
    # Grafana on the NAS (../../telemetry), on https://grafana.<tailnet>/ instead of the box's name and a port.
    grafana = {
      comment = "Grafana on the NAS"
      ports   = [443]
      hosts   = ["tag:nas"]
      # Admins only: it shows every container's logs.
      reach = ["autogroup:admin"]
    }
    # The telemetry intake on the NAS (../../telemetry/intake): zoo's box pushes its metrics and logs here, and its
    # token decides who they are. tag:zoo only, not tag:pollos: the CI runners carry that one and run foreign code.
    # A service of its own, since a grant cannot tell serve paths apart and Grafana's reach must stay admins.
    zoo-intake = {
      comment = "zoo's telemetry intake on the NAS"
      ports   = [443]
      hosts   = ["tag:nas"]
      reach   = ["tag:zoo", "autogroup:admin"]
    }
  }
}

resource "tailscale_service" "this" {
  for_each = local.tailnet_services

  name    = "svc:${each.key}"
  comment = each.value.comment
  ports   = [for port in each.value.ports : "tcp:${port}"]

  depends_on = [tailscale_acl.this]
}

moved {
  from = tailscale_service.deploy
  to   = tailscale_service.this["deploy"]
}

# Reusable, pre-authorized auth key scoped to tag:pollos. Feed it to
# setup/005-tailscale.sh via TS_AUTHKEY; nodes come up already tagged and
# approved, no manual click in the admin console.
#
# Keep `description` to alphanumerics and spaces — Tailscale rejects punctuation
# with "description had invalid characters (400)", so no parentheses, slashes or
# dots, which rules out naming the script here.
resource "tailscale_tailnet_key" "pollos" {
  reusable      = true
  ephemeral     = false # servers must stay registered while powered off
  preauthorized = true
  description   = "pollos box enrollment"
  tags          = ["tag:pollos"]
  expiry        = 7776000 # 90 days (max), in seconds

  depends_on = [tailscale_acl.this] # tag must exist before the key references it
}

# The forgejo-mcp sidecar's one login; its state volume keeps the node after.
resource "tailscale_tailnet_key" "forgejo_mcp" {
  reusable      = false
  ephemeral     = false
  preauthorized = true
  description   = "forgejo mcp sidecar"
  tags          = ["tag:forgejo-mcp"]
  expiry        = 7776000

  depends_on = [tailscale_acl.this]
}

output "forgejo_mcp_authkey" {
  value     = tailscale_tailnet_key.forgejo_mcp.key
  sensitive = true
}

# The Authelia sidecar's one login (../../authelia), the same way.
resource "tailscale_tailnet_key" "authelia" {
  reusable      = false
  ephemeral     = false
  preauthorized = true
  description   = "authelia sidecar"
  tags          = ["tag:authelia"]
  expiry        = 7776000

  depends_on = [tailscale_acl.this]
}

output "authelia_authkey" {
  value     = tailscale_tailnet_key.authelia.key
  sensitive = true
}

# Read with: terraform output -raw tailscale_authkey
output "tailscale_authkey" {
  value     = tailscale_tailnet_key.pollos.key
  sensitive = true
}
# tag:zoo beside tag:pollos on zoo's box, not instead: the ssh rule and the services it hosts select tag:pollos.
# Setting a device's tags here replaces them all, so both are listed.
data "tailscale_device" "zoo" {
  count    = var.zoo_box == "" ? 0 : 1
  hostname = var.zoo_box
}

resource "tailscale_device_tags" "zoo" {
  count     = var.zoo_box == "" ? 0 : 1
  device_id = data.tailscale_device.zoo[0].node_id
  tags      = ["tag:pollos", "tag:zoo"]

  depends_on = [tailscale_acl.this]
}
