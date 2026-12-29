# Telemetry — Prometheus, Loki, Grafana

Hardware metrics, container metrics and logs for the homelab, in one Grafana. The stack runs on the Pi (`nas`) under rootless Docker, as [docker/](../docker/README.md) sets it up; every host reports its own hardware.

- **Node Exporter**, on each host rather than in Docker: CPU, RAM, disks, temperatures, fan, network, SMART and NVMe wear. [host/](host/) installs it.
- **Telegraf** reads per-container CPU, memory and network from the Docker API
- **Blackbox Exporter** checks that the other services on the Pi answer, by the ports in [`.docs/PORTS.md`](../.docs/PORTS.md)
- **Prometheus** stores metrics for 30 days, capped at 10 GB
- **Loki** stores logs for 14 days
- **Alloy** ships every container's logs into Loki; a second Alloy on the Pi itself ships the host journal (kernel, systemd, disk errors) without sudo and SSH lines
- **Grafana** opens on a Homelab overview, with both data sources and the dashboards in place

## Why these parts

Each part exists for one question. Before adding another, check that no part below already answers it.

| Part | Answers | Why it is built this way | If it is gone |
|------|---------|--------------------------|---------------|
| Node Exporter, on the host | how is this machine doing | It reads `/sys`, SMART and NVMe, which a container cannot see; it runs on every host, so one install script covers all | no hardware panels for that host |
| Telegraf | how is each container doing | It reads the Docker API through the socket proxy, so Prometheus never gets the socket | container panels empty |
| Blackbox Exporter | does the service answer | A crashed container vanishes from Telegraf, only a probe notices | no up/down for services |
| Prometheus | what were the numbers | Pull model: a down host shows as down, not as silence; loopback only, it has no login | no history, dashboards empty |
| Loki | what did it say | Logs next to metrics in one Grafana; loopback only, no login | no log panels |
| Alloy in Docker | ship container logs | Reads the Docker API through the proxy, sees no host files | no container logs |
| Alloy on the host | ship the journal | Runs outside Docker so it can drop sudo and SSH lines before anything is stored | no kernel or systemd errors |
| Socket proxy | read Docker safely | Answers only list, inspect, logs, stats and `system/df` (disk use, which also lists images and containers); no create, exec or archive | Telegraf and Alloy lose Docker |
| Grafana | look at all of it | The only door in: its own login, on the LAN and the tailnet only | nothing to look at; data keeps collecting |

## How it fits together

```mermaid
flowchart TB
  subgraph clients["Who looks"]
    you(["You, at home<br/>or on Tailscale"])
  end

  subgraph host["nas — host, root side: touches what is sensitive"]
    serve[["tailscale serve<br/>HTTPS, tailnet admins"]]
    journal[("systemd journal<br/>sudo · SSH · kernel")] --> hostalloy["Alloy on the host<br/>drops auth + authpriv"]
    nodex["node-exporter :9100<br/>Tailscale address only"]
    sock[/"Docker socket<br/>= being the containers user"/]
  end

  subgraph rootless["nas — rootless Docker, user containers: assumed breakable, holds nothing worth stealing"]
    subgraph tnet["network telemetry"]
      grafana["Grafana<br/>127.0.0.1 only, login required"]
      prom["Prometheus<br/>127.0.0.1 only"]
      loki["Loki<br/>127.0.0.1 only"]
      blackbox["Blackbox"]
      alloy["Alloy<br/>container logs"]
      telegraf["Telegraf<br/>container stats"]
    end
    subgraph dnet["network docker-api, internal"]
      proxy["socket-proxy<br/>GET list · inspect · logs · stats · disk use<br/>no create · exec · archive"]
    end
  end

  others["gus · mike · walter · jesse<br/>node-exporter :9100, Tailscale only"]

  you --> serve --> grafana
  grafana --> prom & loki
  prom --> telegraf & blackbox
  prom -- "tailnet" --> nodex & others
  blackbox -- "probe nas:port" --> host
  alloy --> loki
  alloy & telegraf --> proxy --> sock
  hostalloy -- "no sudo, SSH, PAM" --> loki

  classDef guard fill:#fff4e0,stroke:#d98a00,color:#5a3a00
  classDef secret fill:#fde8e8,stroke:#c62828,color:#5b0b0b
  class serve,proxy guard
  class journal,sock secret
  style host fill:#eaf2ff,stroke:#2f6fdb,color:#0b2a5b
  style rootless fill:#f6f6f6,stroke:#777,stroke-dasharray:5 4,color:#333
  style clients fill:#ffffff,stroke:#bbb,color:#333
  style tnet fill:#ffffff,stroke:#999,color:#333
  style dnet fill:#ffffff,stroke:#999,color:#333
```

- **Blue box** — the host, outside Docker: it touches what is sensitive and hands on only what is safe.
- **Grey dashed box** — rootless Docker: assumed breakable, so nothing worth stealing is put in it.
- **Orange** — a gate: the firewall, the socket proxy.
- **Red** — what a container must never get: the journal (only its non-auth lines reach Loki) and the Docker socket (only the proxy holds it, answering reads).
- Everything in the rootless box is the `containers` user on the host, so the design assumes any of it can be compromised and keeps anything worth stealing out of it. Prometheus and Loki have no authentication, so they bind loopback only; the only way in is Grafana, over its tailnet HTTPS name and behind its login. There is no public hostname, on purpose.

## Metrics from apps on other boxes

An app on a pollos box pushes its metrics over OTLP to `https://metrics-intake.<tailnet>.ts.net/api/v1/otlp/v1/metrics`. That is the Tailscale Service `svc:metrics-intake` (`pollos/infra/tailscale.tf`), reachable from `tag:pollos` and admins only, which `make serve` points at Alloy's OTLP receiver and nothing else. Alloy sets `service.namespace` to `pollos` on every push and forwards it to Prometheus, so the series land under `job="pollos/<service>"` (for example `pollos/zoo-backend`) and can never overwrite one this stack scrapes. The query API stays on loopback: a box can add series and read nothing back.

Pushed, not scraped: a swarm cannot publish a port on the tailnet address alone, and a port on every interface of a box that also runs a Cloudflare tunnel is the wrong door. A down app therefore shows as missing data, not as down; its uptime monitor in Better Stack covers that. The series appear under **Drilldown → Metrics**.

Alloy refuses pushes past its memory limit, and the clients retry. What it cannot stop is an app sending a label with unbounded values: each value is a new series in Prometheus, whose memory and shared 10 GB retention it then eats. A misbehaving app is found by its job in `prometheus_tsdb_head_series` and fixed there.

## Ports

- `3211` — Grafana, `127.0.0.1` only
- `3210` — Prometheus through the gateway, `127.0.0.1` only, a login needed; OTLP metrics at `/api/v1/otlp/v1/metrics`
- `3215` — Loki through the gateway, `127.0.0.1` only, a login needed; OTLP logs at `/otlp/v1/logs`
- `3216` — Alloy's OTLP metrics intake, `127.0.0.1` only; `svc:metrics-intake` points here
- `9100` — Node Exporter on every host, on its Tailscale address only
- `12345` — Alloy, the journal shipper on the host, `127.0.0.1` only (its own status and metrics)

Nothing here is published on the LAN. Prometheus, Loki and Node Exporter have no authentication, so this matters most for them: the bind address keeps them off it, whatever the firewall says. Telegraf, Blackbox Exporter and the socket proxy are not published at all; Prometheus scrapes them over the compose network.

## Security

The Pi runs Docker rootless, so every container, whatever it runs as inside, is the `containers` user on the host. The stack keeps what is sensitive off that side, and what is on it from reaching further:

- **Only the socket proxy holds the Docker socket.** Holding it is being the Docker user — `:ro` on a socket restricts nothing — so Alloy and Telegraf ask [socket-proxy](https://github.com/wollomatic/socket-proxy) instead, on an internal network of their own. It answers only reads: list, inspect, logs and stats of containers, and the version handshake. Creating or exec-ing into a container, and reading files out of one (`archive`, `export`), are refused. Inspect does return other containers' environment, so keep secrets out of env where an app allows a file.
- **The host journal** is shipped from the host, without auth and authpriv (above).
- **Loki and Prometheus take a login**, at the [gateway](gateway/nginx.conf) in front of both: one user per caller, listed in [`gateway/users.txt`](gateway/users.txt) with its role, and for Loki its tenant. The gateway sets the tenant (`X-Scope-OrgID`) from the login, so no caller can read or write another's logs, and lets each role reach only its paths. Loki sits on a network with the gateway alone; Prometheus, which has to stay beside the exporters it scrapes, also checks a password of its own, so a container on that network gets 401 too. `make credentials` (part of every `make deploy`) makes a password for each user that has none, in `secrets/gateway/passwords/` on the Pi, and builds every file the gateway, Prometheus, Alloy, Grafana and `heartbeat.sh` read from them; each container gets its own folder under `secrets/run/`, owned by its user. A new caller is a line in `users.txt` and a deploy. The passwords live only on the Pi, since every caller does too: a rebuilt Pi gets new ones from the same command. `gateway/gateway.test.sh` runs it all against the pinned images.
- **Every container** runs without capabilities, with `no-new-privileges` and a read-only root filesystem, and all but the proxy as an unprivileged user.
- **Secrets**: `.env` is owner-only. Grafana's admin password is read only when its database is created; change it in the UI after the first login, and the value in `.env` — which inspect can show — is no longer the password.

## Firewall

The Pi runs `ufw` with incoming traffic dropped by default. Under rootless Docker a published port is an ordinary listener of rootlesskit on the host, so `ufw` applies to it like to any other process — unlike rootful Docker, whose published ports go around it.

The Pi needs no rule for this stack: every port it publishes binds `127.0.0.1` or the Tailscale address, and Prometheus scraping the Pi's own node-exporter and the probes to `nas:<port>` stay on the host and arrive over `lo`, which `ufw` accepts.

Rules it needed before are removed by [`host/firewall.sh`](host/firewall.sh), safe to run again: `ssh <admin>@<pi> sudo sh -s < host/firewall.sh`.

On every other host running node-exporter, the Pi's Prometheus arrives over Tailscale, so if that host runs `ufw`:

```bash
sudo ufw allow in on tailscale0 to any port 9100 proto tcp
```

## Reaching Grafana

- **On Tailscale**: `https://grafana.<tailnet>.ts.net`, the Tailscale Service `svc:grafana` declared in [`pollos/infra/tailscale.tf`](../pollos/infra/tailscale.tf), granted to tailnet admins. It is the only way in. `make up` publishes it (`make serve`), and the Docker user must be the tailscale operator (`sudo tailscale set --operator=containers`). For Grafana's own links to use it, set `GF_SERVER_ROOT_URL` in `.env`.
- **When the name is down**: `ssh -L 3211:127.0.0.1:3211 containers@<pi>`, then `http://localhost:3211`.
- **From the internet** — not at all; Grafana has no public hostname. Reach it over Tailscale.

Prometheus and Loki are not reachable from outside the Pi; their data is in Grafana. For the raw API, `ssh -L 3210:127.0.0.1:3210 containers@<pi>`, with the `preview` login (`secrets/gateway/passwords/preview` on the Pi).

## Heartbeat

Nothing outside the tailnet can probe Grafana, so the Pi reports instead. [`heartbeat.sh`](heartbeat.sh) runs every minute and pings a Better Stack heartbeat only while Grafana and Prometheus answer and Loki has both a recent container log and a recent journal line. Better Stack alerts after 10 minutes of silence, which covers a dead stack, a dead Pi and a lost uplink. The heartbeat is `betteruptime_heartbeat.telemetry` in [`pollos/infra/monitoring.tf`](../pollos/infra/monitoring.tf).

Its URL is a secret and stays out of git. Once, after the Terraform apply:

```bash
# on a laptop, in pollos/infra: print it into the Pi's gitignored file
make -s telemetry-heartbeat-url | ssh <admin>@<pi> 'sudo -u containers sh -c "umask 077; cat > <stack folder>/heartbeat.url"'
# on the Pi, as the Docker user, in the stack folder
make cron-install
```

## Alerts

Prometheus evaluates the rules in [`prometheus/rules`](prometheus/rules) every minute, and [`heartbeat.sh`](heartbeat.sh) reports them to a second Better Stack heartbeat, `betteruptime_heartbeat.telemetry_alerts` in [`pollos/infra/monitoring.tf`](../pollos/infra/monitoring.tf): a plain ping while none fires, `/fail` with one line per firing alert when some do, which opens an incident with an e-mail. The next plain ping resolves it. When the set of firing alerts changes, the script closes the open incident first, so a warning turning critical mails again. A heartbeat, not Better Stack's Grafana integration, because the free plan refuses that.

What they warn about is storage first, before anything stops writing:

- **A disk filling up**, node-exporter's own rules: under 40 % free and full within 24 h at the 6 h trend, under 20 % and within 4 h, under 5 % free whatever the trend, and critical under 3 %, where Loki refuses writes. Each keeps firing 15 minutes after it clears, so a trend near the line does not mail on every flip.
- **Loki refusing lines**: discarded for any reason, a tenant over its ingestion limit included, and its write-ahead log failing on a full disk, which Loki counts apart from discards.
- **Nothing to read**: node-exporter on `nas` or Loki not scraped for 15 minutes, which would leave the rules above quiet.

And about the disks themselves, on every host, while a dying one can still be copied off ([`prometheus/rules/disks.yml`](prometheus/rules/disks.yml)):

- **A disk failing**: SMART's own verdict, a new uncorrectable, pending, reallocated or NVMe media error in the last day, an NVMe critical warning (spare below threshold, read-only media, overheating), and a filesystem gone read-only, which `errors=remount-ro` makes of a failing root disk.
- **Wear and heat**: an SSD at 80 % of its life (NVMe's rated endurance, SATA's own `SSD_Life_Left`), or an NVMe drive over 70 °C for 30 minutes.
- **Self-tests**: the last long test failed, or none finished in eight days of power-on time; a disk never tested counts from hour 0.
- **Nothing to read**: any other host not scraped for 15 minutes, or its SMART, NVMe or smart-health file not rewritten for an hour (a collector timer that stopped and left its last values in place) or not readable at all.

It reads Prometheus's `/api/v1/rules` with `jq`, which [`host/node-exporter.sh`](host/node-exporter.sh) installs on the Pi. The report runs whatever the rest of the stack's health, since a full disk is also what stops Loki. It fails the heartbeat too when a rule cannot evaluate or fewer rules are loaded than the script expects (`RULES`, the alerting rules of every file in `prometheus/rules` together; recording rules do not count). Prometheus down means no report at all, so the alerts heartbeat goes quiet and raises its own incident after 10 minutes. It has the same maintenance window as the liveness heartbeat (the router's nightly reboot), so an alert that fires in that window is reported after it. A dead Pi therefore raises both heartbeats. [`prometheus/tests`](prometheus/tests) drives each rule to firing and not, with `promtool test rules`, in `make check`.

The URL is a secret and stays out of git. Once, after the Terraform apply, before the first deploy (a deploy refuses to copy while `alerts.url` is missing):

```bash
# on a laptop, in pollos/infra
make -s telemetry-alerts-heartbeat-url | ssh <admin>@<pi> 'sudo -u containers sh -c "umask 077; cat > <stack folder>/alerts.url"'
```

To see it work end to end, put a rule that always fires in `prometheus/rules` on the Pi (`expr: vector(1)`, `for: 0s`), restart Prometheus, and wait two minutes: the incident carries its name. Remove it and the next ping resolves it. That file breaks the rule count, which the incident also says. Prometheus's rules and their state are in Grafana under **Alerting**, read-only.

## First-time setup

Once per host, as an admin with sudo — the Docker user has none:

```bash
# on the Pi only: memory accounting for rootless containers, then reboot
sudo sh telemetry/host/docker-host.sh && sudo reboot

# on the Pi only: its journal into Loki, from the host, after the first make deploy (it makes the password)
curl -fsSL https://raw.githubusercontent.com/landsman/homelab/main/telemetry/host/journal.sh | sudo sh -s install ~containers/dev/apps/telemetry

# on every host, the Pi and each pollos box
curl -fsSL https://raw.githubusercontent.com/landsman/homelab/main/telemetry/host/node-exporter.sh | sudo sh
```

Then on the Pi, as the Docker user (`containers`), from a login shell so `$XDG_RUNTIME_DIR` points at the rootless socket:

```bash
install -m 600 .env.example .env   # set the admin user and password; owner-only, it holds the password
make up
```

Clone the repo onto the RAID, not the SD card. The data itself is in named volumes, which live under Docker's data-root on the RAID wherever the checkout is.

`make` with no target lists the rest.

The admin password is read only when Grafana creates its database. Changing it in `.env` later does nothing; change it in Grafana under your profile. (`grafana cli admin reset-admin-password` works too, but puts the password on a command line.)

## Host metrics

[`host/node-exporter.sh`](host/node-exporter.sh) installs Debian's `prometheus-node-exporter` and its collectors, bound to the host's Tailscale address on port 9100. Prometheus scrapes every host by MagicDNS name (`job="node"` in `prometheus/prometheus.yml`); a host is added there and nowhere else.

Several hosts at once, from this checkout, over SSH with passwordless sudo (a host that fails is named, the rest still run); the boxes are in [`../pollos/README.md`](../pollos/README.md), each as `<name>.pollos`:

```bash
make hosts-install HOSTS="<box>.pollos <box>.pollos ..."
make hosts-install HOSTS=<admin>@<pi>       # the Pi, as its admin user
```

On one host by hand, from `main`:

```bash
curl -fsSL https://raw.githubusercontent.com/landsman/homelab/main/telemetry/host/node-exporter.sh | sudo sh -s status     # units, and whether metrics are served
curl -fsSL https://raw.githubusercontent.com/landsman/homelab/main/telemetry/host/node-exporter.sh | sudo sh -s uninstall
```

- **Updates** come with `apt upgrade`. Package files are never edited: the listen address is a socket unit, the flags a drop-in, so an upgrade does not stop to ask about them.
- **Tailscale address changed** — re-run the install; it rebinds.
- **SMART and NVMe wear** come from the collectors package's own timers, every 15 minutes, into `/var/lib/prometheus/node-exporter/`.
- **SATA wear and self-tests**, which the packaged smartmon collector leaves out (`SSD_Life_Left`, lifetime writes, the last self-test), come from [`host/smart-health.sh`](host/smart-health.sh), which the install puts in `/usr/local/sbin/smart-health` with its own timers: every 15 minutes, and a long self-test on Sunday at 04:00, the first one at install. `smartd.conf` stays untouched, being a package conffile. Installing from a branch takes its copy with `SMART_HEALTH_SRC=<raw URL>`.
- **More flags** go in `ARGS` in `/etc/default/prometheus-node-exporter`, which the drop-in still passes on.

[`host/docker-host.sh`](host/docker-host.sh) prepares the Pi that runs the stack. The Raspberry Pi kernel ships with the memory cgroup off, so without it no container reports memory. It also delegates cpuset and io to rootless containers, on top of the cpu, memory and pids systemd delegates by default, as Docker documents. Safe to re-run; `make test` checks the `cmdline.txt` edit on a copy.

[`host/journal.sh`](host/journal.sh) ships the Pi's journal. Grafana Alloy runs on the host as a systemd service in the `systemd-journal` group (its package also adds `adm`, which reads `/var/log` on the host; nothing from there is shipped), so no container ever gets the journal files, and pushes to Loki on `127.0.0.1:3215`. Loki is on the rootless side like every container, so it drops the `auth` and `authpriv` facilities first — sudo command lines (with any `VAR=secret` typed on them), SSH logins, PAM sessions. Those stay in `journalctl` on the host; kernel, systemd, disk and USB errors go through. `install` (default), `status` and `uninstall`, the same way as node-exporter; updates come with `apt upgrade` from Grafana's apt repository, which the script adds, pinned so that it can supply `alloy` and nothing else.

## What is where in Grafana

Five committed dashboards, linked to each other in their headers, and Node Exporter Full, all in the Homelab folder. Reboots and container restarts are marked on the graphs; Forgejo - Runners marks reboots only.

- **Homelab** (home) — is anything wrong right now: services down, hosts not reporting, NVMe warnings, read-only filesystems, RAID, pending reboots, each machine's CPU temperature, memory and fullest disk, and the latest error lines. Each tile links to the dashboard with the detail.
- **Hardware** — one table row per host (up, uptime, CPU temperature, CPU, memory, fullest disk, read-only filesystems, SSD wear (NVMe and SATA) and NVMe warnings, updates, reboot), coloured only where something needs attention; click a host to show only its row, then expand it. Below, a collapsed row per host: load, memory, swap, every temperature sensor, CPU and I/O wait, disks, disk and network throughput, fan, NVMe health, and how old the 15-minute collector data is. At the bottom, the Pi's kernel and systemd errors.
- **Applications** — the service probes (up/down over time, response time), then a collapsed row per compose project: memory, CPU as a share of the Pi, network and uptime of each container, error lines and the logs. There are no request metrics yet; an app that pushes OTLP shows up under **Drilldown → Metrics**. Containers started outside compose have no project and do not appear here, and the CPU panel is empty while the Pi's node-exporter is down, since it divides by the Pi's core count.
- **Forgejo - Runners** — whether each box that runs a Forgejo runner is up, its OS, pending updates, free disk, CPU and memory, the last day by default.
- **NAS** — the Pi alone: its hardware graphs and NVMe health, free space on every filesystem, memory by container and its system errors.
- **Node Exporter Full** — every metric of one host, from grafana.com.
- **Drilldown → Logs / Metrics** — everything, with no query to write.

A few readings that mislead if taken at face value:

- **NVMe critical warning** is a bitmap from the drive, not a counter: anything but 0 is a problem.
- **NVMe wear, SMART and updates** come from timers every 15 minutes; the Collector age tile says how fresh they are. Temperatures come from the kernel instead and are live.
- **RAID0** never marks a member as failed: a dying NVMe shows in its health and in the journal before the array goes.
- **A crashed container** drops out of the container panels rather than showing as down; the probes are what catch it.

### Plugins

The data sources come in the image. The two Drilldown apps the dashboards lean on (Logs and Metrics) are not, so Grafana downloads them on first start — pinned in `compose.yml` (`GF_PLUGINS_PREINSTALL`) and never auto-updated, so a new plugin arrives only through a reviewed change. The three unused apps (traces, profiles, advisor) are disabled.

[Renovate](https://docs.renovatebot.com/) (`renovate.json` at the repo root) bumps those two pins from grafana.com's plugin API, after the same 7-day wait as Dependabot; it touches nothing else, Dependabot keeps the images. It needs the Renovate GitHub app installed on the repository. Neither can see advisories for Grafana plugins — there is no feed for them — so a security release is picked up like any other, once it is 7 days old, or by bumping the pin by hand.

### Changing a dashboard

Homelab, Hardware, Applications, Forgejo runners and NAS are committed JSON in `grafana/dashboards/`; Node Exporter Full is downloaded by `make up`.

`make dashboard-preview` ([`dashboard-preview/`](dashboard-preview/)) shows the files of this checkout in a throwaway Grafana on your Mac, on the Pi's live data, before anything is merged.

A change can be made and saved in the UI. It stays — across restarts too — until that dashboard's JSON file changes, which then overwrites it. The home page is the exception: it always renders `homelab.json` itself, cannot be saved, and shows a UI change only once it is back in the file; edit Homelab under Dashboards → Homelab instead. So to keep a change, put it back into the file. **Not through the UI's export**: Grafana 13 exports the new v2 format, which the file provisioning here refuses to load. The API still returns the classic JSON, including what was saved in the UI:

```bash
curl -su "<admin user>:<password>" http://localhost:3211/api/dashboards/uid/hardware \
  | python3 -c 'import json,sys; d=json.load(sys.stdin)["dashboard"]; d.pop("id", None); json.dump(d, sys.stdout, indent=2)' \
  > grafana/dashboards/hardware.json
```

Library panels do not work with file provisioning; repeat the panel instead.

## Uptime

Two things watch uptime, for different questions:

- **BetterStack** (`pollos/infra`, status page on status.pollos.cz) polls from outside the home network and sends alerts: each pollos box's health tunnel and the public apps. It keeps working when the whole home is down, which nothing running at home can.
- **This stack** probes every service on the Pi every 15 seconds, including those with no public address, and keeps the history. It alerts on storage through a second Better Stack heartbeat (see [Alerts](#alerts)), and it cannot report the Pi being down; the heartbeat does.

## Adding an application

- **Logs** — nothing to do. Alloy picks up every container on the Pi, labelled `container` and `compose_project`.
- **Metrics it exposes on `/metrics`** — add a job to `prometheus/prometheus.yml` with the target at `nas:<host port>` over the tailnet.
- **OpenTelemetry** — not yet. Do not join an app to the `telemetry` network to reach Prometheus and Loki: neither has authentication, so the app could read every log and forge metrics. Pushing needs a write-only path first, such as an OTLP receiver in Alloy on a network of its own.

- **Uptime** — add its URL to the `blackbox` job.

## Private dashboards and collectors

This repository is public, so what says something about a private project lives in a private one. Both halves use what Grafana and Prometheus already have.

**Dashboards: [Git Sync](https://grafana.com/docs/grafana/latest/as-code/git-sync/).** Grafana pulls them from the private repository every minute, with no public address and no deploy step; edits made in Grafana can be committed back. It is on by default since Grafana 13. Connect the repository under **Administration → Provisioning**, with a token limited to that one repository, or keep the `Repository` resource as a file in the private repository and [push it with `gcx`](https://grafana.com/docs/grafana/latest/as-code/git-sync/git-sync-setup/set-up-code/). It syncs dashboards and folders only, and keeps them in their own folder beside the ones committed here.

**Metrics: a scrape file.** `prometheus.yml` also reads every `prometheus/projects/*.yml` in the stack folder on the Pi. The private repository's deploy copies its file there, readable by all (mode 644, the folder 755), checks it, then reloads:

```bash
docker exec prometheus promtool check config /etc/prometheus/prometheus.yml && docker kill --signal HUP prometheus
```

[`project-deploy/`](project-deploy/) does the copy, the check and the reload, and puts the previous files back when the check fails; the private repository checks this one out and runs `telemetry/project-deploy/project-deploy.sh <its name> scrape/`. The Pi then holds exactly what is in that folder for that repository, so removing a file or a project folder there and deploying removes it from the Pi.

A file Prometheus cannot read or parse leaves it running on the old config, and it would not start again; the heartbeat stops until that is fixed. A deploy from here leaves the file alone.

[`projects-example/`](projects-example/) is a layout to copy, one folder per project. On the Pi the folder is flat, because Prometheus takes a wildcard only in the file name, so `scrape/my-app/metrics.yml` of repository `work` is `work.my-app.metrics.yml` there.

**That repository is trusted as much as this one.** Reloading needs the Docker user, which controls the whole stack and reads its `.env`, and a scrape job can fetch from anything the Prometheus container reaches. Grafana encrypts the Git Sync token with its default, public `secret_key`, so limit the token to that repository.

A private collector is a container of that repository's own compose project, publishing its metrics on the Tailscale address. Alloy already ships the logs of every container on the Pi, so it needs nothing for those.

## Data

Metrics, logs, Grafana's database and Alloy's read positions are named volumes (`telemetry_prometheus`, `telemetry_loki`, `telemetry_grafana`, `telemetry_alloy`). No backups, on purpose: metrics keep 30 days and logs 14, and both fill up again on their own. `make destroy CONFIRM=yes` deletes all of it.

## Limits

What this does not do yet, so nobody assumes it does:

- **Alerts cover storage only.** A hot NVMe, a service down on the Pi or a failed backup shows on the Homelab dashboard and nowhere else; someone has to look. A new rule goes beside the storage ones. Better Stack is the only way out; e-mail and push from Grafana itself are https://github.com/landsman/homelab/issues/718.
- **No memory limits** on Prometheus or Loki, and Loki has a time limit (14 days) but no size cap. A noisy app can grow either until the Pi runs short.
- **No Supabase metrics.** The hosted projects are not scraped; [Supabase's guide](https://supabase.com/docs/guides/telemetry/metrics/grafana-self-hosted) is the way in.
- **Checked only on the Pi itself**, not before merging: MagicDNS names resolving from a rootless container, the host Alloy reading the journal, container memory after the reboot, and the Pi 5's temperature and fan sensors. [When something is missing](#when-something-is-missing) covers each.

## When something is missing

- **A host is down in "Hosts not reporting"** — `node-exporter.sh status` on that host. Prometheus reaches it by MagicDNS name, so the host has to be on the tailnet under that name, and its firewall has to let 9100 in on `tailscale0` (see [Firewall](#firewall)).
- **Container memory is zero** — `docker-host.sh` has not run on the Pi, or it has not been rebooted since.
- **No journal logs** — `journal.sh status` on the Pi. It needs the stack up, since it pushes to Loki on `127.0.0.1:3215`, the `alloy` user in `systemd-journal` (`id alloy`), and the current `homelab-journal` password: after a new one, run `journal.sh install` again.
- **401 from Loki or Prometheus** — the caller's password is not the one in `secrets/gateway/passwords/` (rerun `make credentials`), or the user is not in `gateway/users.txt` with that role. `docker logs gateway` names the user.
- **No logs at all**: Loki refuses writes (`500 Ingester is shutting down`, `wal_disk_full_failures_total` above 0) once the disk under its volume passes `ingester.wal.disk_full_threshold`: 97 % here, since the RAID is shared with the media. Free space first; raising it further only moves the wall. The Homelab dashboard's disk panel shows it.
- **Every host and service down after a reboot** — the containers started before Tailscale took over DNS, so MagicDNS names do not resolve inside them. `docker compose up -d --force-recreate prometheus blackbox-exporter`, and check with `docker compose exec prometheus wget -qO- nas:9100/metrics | head`.
- **A service shows down that is running** — the probes go to `nas:<port>` over the tailnet, so the service has to publish on all interfaces, not `127.0.0.1`.
