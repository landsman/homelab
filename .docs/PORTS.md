# Ports

Host ports exposed by containers on the Pi. Source of truth: each service's `compose.yml`.

| Port | Service                               | Notes                                      |
|------|---------------------------------------|--------------------------------------------|
| 8002 | [archivebox](../archivebox)           |                                            |
| —    | [authelia](../authelia)               | no host port; 443 on its own tailnet node, 9091 inside the sidecar |
| 20299 | cloudflared-health ([pollos/setup/003-monitoring.sh](../pollos/setup/003-monitoring.sh)) | health connector metrics, 127.0.0.1 only; not a container |
| 8080 | [dashboard](../dashboard)             | nginx (also tailscale serve → 443 at /dashboard)    |
| 5432 | [database](../database) (postgres 17) |                                            |
| 222  | [forgejo](../forgejo) SSH             | git over SSH                               |
| 3000 | [forgejo](../forgejo)                 | web UI                                     |
| —    | [forgejo-mcp](../forgejo-mcp)         | no host port; 443 on its own tailnet node, 8080 inside the sidecar |
| 3001 | [ip-service](../ip-service)           |                                            |
| 9925 | [mealie](../mealie)                   |                                            |
| 8001 | [readeck](../readeck)                 |                                            |
| 3210 | [telemetry](../telemetry) (gateway, prometheus) | 127.0.0.1 only, login; OTLP at /api/v1/otlp |
| 3211 | [telemetry](../telemetry) (grafana)   | `127.0.0.1`, reached as `svc:grafana` → 443 |
| 3215 | [telemetry](../telemetry) (gateway, loki) | 127.0.0.1 only, login; OTLP logs at /otlp |
| 3216 | [telemetry](../telemetry) (intake)    | 127.0.0.1 only, reached as `svc:zoo-intake` → 443 |
| 9100 | [telemetry](../telemetry/host) node-exporter | on the host, not Docker; Tailscale address only; every host |
| 12345 | [telemetry](../telemetry/host) Alloy, journal shipper | on the host, not Docker; 127.0.0.1 only (its own status and metrics) |
| 8005 | [miniflux](../miniflux)               | RSS reader web UI                          |
| 8004 | [whisper-server](../whisper) | speech-to-text API; pollos nodes (not the Pi), 127.0.0.1 only — SSH tunnel |
| 8003 | [yt-archive](../yt-archive)           | MeTube web UI (also tailscale serve → 443) |

## Adding a service

Pick the next free port, add it here, and mirror it in the service README under a `## Ports` heading.
