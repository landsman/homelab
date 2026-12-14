# Ports

Host ports exposed by containers on the Pi. Source of truth: each service's `compose.yml`.

| Port | Service                               | Notes                                      |
|------|---------------------------------------|--------------------------------------------|
| 8002 | [archivebox](../archivebox)           |                                            |
| —    | [authelia](../authelia)               | no host port; 443 on its own tailnet node, 9091 inside the sidecar |
| 20299 | cloudflared-health ([pollos/setup/003-monitoring.sh](../pollos/setup/003-monitoring.sh)) | health connector metrics, 127.0.0.1 only; not a container |
| 8080 | [dashboard](../dashboard)             | nginx (also tailscale serve → 443 at /dashboard)    |
| 5432 | [database](../database) (postgres 17) |                                            |
| 8000 | [database](../database) (adminer)     | DB admin UI                                |
| 222  | [forgejo](../forgejo) SSH             | git over SSH                               |
| 3000 | [forgejo](../forgejo)                 | web UI                                     |
| —    | [forgejo-mcp](../forgejo-mcp)         | no host port; 443 on its own tailnet node, 8080 inside the sidecar |
| —    | [zoo](../zoo)                         | no host port; 8080 inside the stack's private network, reached by its tunnel connector only |
| 3001 | [ip-service](../ip-service)           |                                            |
| 9925 | [mealie](../mealie)                   |                                            |
| 8001 | [readeck](../readeck)                 |                                            |
| 3210 | [telemetry](../telemetry) (prometheus) | 127.0.0.1 only; OTLP at /api/v1/otlp      |
| 3211 | [telemetry](../telemetry) (grafana)   | dashboards                                 |
| 3215 | [telemetry](../telemetry) (loki)      | 127.0.0.1 only; OTLP logs at /otlp         |
| 9100 | [telemetry](../telemetry/host) node-exporter | on the host, not Docker; Tailscale address only; every host |
| 12345 | [telemetry](../telemetry/host) Alloy, journal shipper | on the host, not Docker; 127.0.0.1 only (its own status and metrics) |
| 8005 | [miniflux](../miniflux)               | RSS reader web UI                          |
| 8004 | [whisper-server](../whisper) | speech-to-text API; pollos nodes (not the Pi), 127.0.0.1 only — SSH tunnel |
| 8003 | [yt-archive](../yt-archive)           | MeTube web UI (also tailscale serve → 443) |

## Adding a service

Pick the next free port, add it here, and mirror it in the service README under a `## Ports` heading.
