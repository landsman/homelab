# infra

What Tailscale and its provider cannot do here is in [CAVEATS.md](CAVEATS.md).
Who reaches what on the tailnet, and why: [TAILNET.md](TAILNET.md).

Terraform for everything around [pollos](../README.md) that isn't the site
itself: Cloudflare DNS and Pages domains, the Worker's custom domain, per-node
health tunnels, BetterStack monitors and status page, and the Tailscale tailnet
policy.

| File                      | Manages                                                                |
| ------------------------- | ---------------------------------------------------------------------- |
| `main.tf`                 | providers, R2 state backend, Pages project + apex/www DNS and redirect  |
| `monitoring.tf`           | health tunnels per node (pollos boxes + nas), BetterStack monitors, `health_tunnel_tokens` |
| `status_page.tf`          | status.pollos.cz page, sections, resources                              |
| `maintenance-schedule.tf` | status-page maintenance windows (via the generic REST provider)         |
| `microsite-ws.tf`         | custom domain for the realtime [Worker](../microsite-ws/README.md)      |
| `tailscale.tf`            | tailnet ACL, `tag:pollos` enrollment key, `tailscale_authkey`           |

## Apply

**There is no local apply.** `.github/workflows/pollos-deploy.yml` runs
`terraform apply -auto-approve` on push to `main` — merging is the deploy.

## On a laptop, from the start

1. **Terraform**, the version pinned in [`mise.toml`](../../mise.toml) at the repo root, with
   [mise](https://mise.jdx.dev) activated in the shell: `make install`.
2. **Checks**, no credentials needed: `make ci` before pushing, `make fmt` to format.
3. **Outputs**, read from the real state: `make authkey`, `make forgejo-mcp-authkey`,
   `make authelia-authkey`, `make tunnel-tokens`. Each asks for the R2 credentials from 1Password
   and prints a secret and nothing else ([Reading state](#reading-state)).

## Credentials

The deploy jobs run under the **`pollos`** GitHub environment. A job can
reference exactly one environment, so everything the workflow reads must live
there. A secret in the wrong environment resolves to an **empty string** instead
of failing, which surfaces later as a confusing 401 or a malformed URL.

| Name                                   | Kind   | Where to get it                                                                     |
| -------------------------------------- | ------ | ----------------------------------------------------------------------------------- |
| `POLLOS_CZ_CF_API_TOKEN`               | secret | Cloudflare → My Profile → API Tokens. Scopes: `Account · Cloudflare Pages · Edit`, `Account · Workers Scripts · Edit`, `Account · Cloudflare Tunnel · Edit` (listed as **Argo Tunnel (Legacy)**), `Zone · DNS · Edit` on `pollos.cz` |
| `POLLOS_CZ_R2_ACCESS_KEY_ID`           | secret | Cloudflare → R2 → API → Manage API tokens. Object Read/Write on `pollos-cz-tf-state` |
| `POLLOS_CZ_R2_SECRET_ACCESS_KEY`       | secret | same token, shown once at creation                                                  |
| `POLLOS_BETTERUPTIME_API_TOKEN`        | secret | BetterStack → Settings → API tokens                                                 |
| `POLLOS_TAILSCALE_OAUTH_CLIENT_ID`     | secret | Tailscale → [Trust credentials](https://login.tailscale.com/admin/settings/trust-credentials) → Credential → OAuth (see below) |
| `POLLOS_TAILSCALE_OAUTH_CLIENT_SECRET` | secret | same credential, shown once at creation                                             |
| `POLLOS_CZ_CF_ACCOUNT_ID`              | var    | Cloudflare account ID — dashboard URL, or Workers & Pages → Account details          |
| `POLLOS_CZ_CF_ZONE_ID`                 | var    | `pollos.cz` zone → Overview → API section                                           |

Adding one — `gh` prompts for the value so it never lands in shell history:

```sh
gh secret set POLLOS_CZ_CF_API_TOKEN --repo landsman/homelab --env pollos
gh variable set POLLOS_CZ_CF_ZONE_ID --repo landsman/homelab --env pollos
```

GitHub never returns a secret's value, not even to an admin. Rotating or moving
one always means re-entering it from 1Password.

### Tailscale OAuth client

[Trust credentials](https://login.tailscale.com/admin/settings/trust-credentials)
→ **Credential** → **OAuth**, scopes **Policy File → Write**, **Auth Keys →
Write**, **Services → Read and Write** (for `tailscale_service`; Read is not implied, and without it every Services call is a 404) and **Devices → Core → Write** (for `tailscale_device_tags`, `tag:zoo` on the zoo box; without it the apply fails with `calling actor does not have enough permissions` (403)), tagged `tag:terraform`. (Tailscale replaced the old *OAuth clients*
page with this one.)

Chicken-and-egg on first setup: the client can't be tagged `tag:terraform` until
that tag exists in the policy, and Terraform is what writes the policy. So
declare it by hand once in
[Access controls](https://login.tailscale.com/admin/acls/file) before creating
the client:

```json
"tagOwners": {
    "tag:terraform": ["autogroup:admin"],
    "tag:pollos":    ["autogroup:admin", "tag:terraform"],
},
```

The first apply then overwrites the policy with the identical `tagOwners` from
`tailscale.tf`. Note that `tailscale_acl` owns the **whole** policy file
(`overwrite_existing_content`), so anything clicked into the admin console is
discarded on the next apply. Exit node approvals live per-device under Machines,
not in the policy, so those survive.

## Reading state

Both runbooks below read a value Terraform minted, which means initialising the
R2 backend for real. Every output target does that through [`state.sh`](state.sh), which asks
for the three values it needs, the same ones the `pollos` environment holds: the account id
(`POLLOS_CZ_CF_ACCOUNT_ID`), then the R2 token's key id and secret
(`POLLOS_CZ_R2_ACCESS_KEY_ID`, `POLLOS_CZ_R2_SECRET_ACCESS_KEY`), these two typed without echo.
Nothing is written to disk; they live as long as the one command. Already in the environment,
for instance under `op run`, they are not asked for.

The prompts go to the terminal and the secret to stdout alone, so the targets compose:

```sh
TS_AUTHKEY=$(make -s authkey)     # or: make -s authkey | pbcopy
```

**Don't copy these out of the terminal by eye.** Terraform prints raw output
without a trailing newline, so zsh marks the line end with an inverse `%` —
select the key and you select the `%` with it, and Tailscale rejects it as
`invalid key: unable to validate API key`, which reads like a broken key rather
than a copy-paste artifact. Command substitution and `pbcopy` both avoid it.

The endpoint goes in as `-backend-config` rather than a variable because Terraform
resolves the backend **before** variables exist, so a `backend` block can't
reference `var.*`; the key pair as `AWS_*` in the environment. CI does the same from
the `pollos` environment.

Outputs are marked `sensitive`, which keeps them out of plan/apply logs but
**not** out of the state file. Anyone with the R2 credentials can read every
secret in there.

### Enroll a box on Tailscale

Puts a box on the tailnet as a plain node, reachable by MagicDNS name from
anywhere. Script: [`../setup/005-tailscale.sh`](../setup/005-tailscale.sh).

```sh
TS_AUTHKEY=$(make -s authkey)

# on the box (gus/mike/walter/jesse/saul), as root:
TS_AUTHKEY="$TS_AUTHKEY" wget -qO- https://pollos.cz/tailscale.sh | sh
```

Upgrade it later, from the laptop, one box at a time:

```sh
ssh <node>.pollos 'sudo sh -s upgrade <version>' < pollos/setup/005-tailscale.sh
```

The key is reusable and pre-authorized, so one key enrolls every box. It expires
after 90 days (Tailscale's maximum) and the next apply mints a replacement.

### Connect a host to its health tunnel

Gives a host the connector token for its own tunnel and nothing else — the
pollos boxes and nas alike. Script: [`../setup/003-monitoring.sh`](../setup/003-monitoring.sh).

```sh
make tunnel-tokens    # one token per node

# on the host, as root; it prompts for the token:
wget https://pollos.cz/monitoring.sh
sudo sh monitoring.sh

systemctl status cloudflared-health                # active
ps -eo args | grep [c]loudflared                   # --token-file, never a token
curl -sI https://<node>-health.pollos.cz           # HTTP/2 200
```

Paste the token at the prompt, never as `sudo TUNNEL_TOKEN=...`: sudo writes the
variables on its command line into the journal, where the token outlives the
session. `make tunnel-tokens` prints what the last apply stored; after a
**Refresh token** in the dashboard, copy the new one from there, or run the
deploy first.

The connector always runs as its own `cloudflared-health.service`: the token in
a root-only file handed over as a systemd credential, a throwaway
`DynamicUser`, and no access to `/mnt`, `/home`, other processes or localhost.
An existing `cloudflared.service` is removed only if it connects the same
tunnel — an older health connector — which the script decides by the tunnel id
in the tokens; a main tunnel, as on nas, is a different tunnel and is left
alone. `sh monitoring.sh same-tunnel <unit file> <token>` shows that decision,
and `pollos/microsite/tests/monitoring.test.sh` pins it down.

cloudflared comes from the latest GitHub `.deb` wherever Cloudflare's apt
repository is not set up (the pollos boxes; a re-run updates it); on nas, apt
owns it. Either way the unit keeps the binary it started with until it restarts:
after `apt upgrade`, run `systemctl restart cloudflared-health` (a reboot does
too). `sudo sh monitoring.sh update` does both — the latest cloudflared, then
every running connector restarted — and needs no token:

```sh
ssh <node>.pollos 'sudo sh -s update' < pollos/setup/003-monitoring.sh
```

`sudo sh monitoring.sh uninstall` removes the unit and its token and
nothing else.

## Adding a tailnet service

A Tailscale Service gives a thing on a box a name of its own, `https://<name>.<tailnet>/`, and its own port 443,
reachable only by whom the policy says. One entry in `local.tailnet_services` (`tailscale.tf`) holds all of it:
the service, the boxes allowed to host it, and who may reach it on which ports.

The order matters. A box that advertises a service before it exists is never served, see
[CAVEATS.md](CAVEATS.md#a-service-a-box-advertised-before-it-existed-is-never-served).

1. Add the entry and merge. The apply creates the service and writes the policy that approves the hosts and the
   grant.
2. Then deploy whatever advertises it. On the box that is
   `sudo tailscale serve --service=svc:<name> --https=443 http://127.0.0.1:<port>`, from that thing's own deploy
   script.
3. Check it on the box: `tailscale status --json` lists the service under `Self.CapMap."service-host"`. Then check
   the name from a device of someone the grant covers.

The OAuth client needs Services **Read** as well as Write, see
[CAVEATS.md](CAVEATS.md#every-services-call-is-not-found-404-the-oauth-client-lacks-services-read).

## Adding a node

1. Add the hostname to `local.monitor_nodes` in `monitoring.tf` — one list drives
   the health tunnel, DNS record, BetterStack monitor and status-page entry —
   and to `local.paused_nodes`, so the monitor starts paused. Its token only
   exists after the apply, so without that it alerts before the connector can
   possibly be running.
2. Merge to `main` and let the workflow apply.
3. Run both runbooks above on the new box, plus the rest of
   [`../setup`](../setup).
4. Once `https://<node>-health.pollos.cz` answers 200, remove the node from
   `local.paused_nodes` and merge. Unpause in Terraform, not in the BetterStack
   UI: the next apply would pause it again.
