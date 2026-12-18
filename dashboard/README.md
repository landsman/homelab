# Dashboard

Homelab status dashboard served on a Raspberry Pi. Displays real-time status for external services and homelab infrastructure.

## Features

- Live status cards fetched every 60 s — GitHub, GitLab, Claude, JetBrains AI, Docker, npm, Maven, Perplexity, Figma, Toggl, 37signals, Google Workspace
- Supports three status platforms: **Atlassian Statuspage**, **status.io**, **Instatus**, and a custom **Google Workspace** adapter
- Masonry card layout that fills available screen width (4K-friendly)
- Drag-and-drop card reordering, persisted to `localStorage`
- Collapsible sections — **External Services** and **Homelab**
- Configurable locale and timezone (saved to cookies)
- Dark theme

## Stack

- Vite + React + TypeScript + Tailwind CSS
- [@tanstack/react-query](https://tanstack.com/query) for data fetching
- [@dnd-kit](https://dndkit.com) for drag and drop

## Development

```bash
make dev        # install deps and start hot-reload dev server
make preview    # production build + local preview
```

## Build & deploy

```bash
make build              # compile static assets into dist/
make docker-build       # Docker image for Raspberry Pi (linux/arm64)
make docker-build-local # Docker image for current platform (local testing)
make docker-run         # run the container on port 8080
```

The Docker image is a two-stage build: `node:20-alpine` compiles the app, `nginx:alpine` serves the static output.

## Quality

```bash
make qa       # typecheck + format check + lint + unit tests
make format   # auto-format all files with oxfmt
make lint     # oxlint only
make test     # unit tests (vitest) + deploy shell tests
make e2e      # end-to-end tests (Playwright, Chromium) — starts the dev server itself
make e2e-head # the same run in one visible browser, slowed down to be watchable
              #   SLOW_MO=1000 to slow it further, ARGS="--debug" to step through
make bdd      # Cucumber feature files; HEADED=1 SLOW_MO=500 to watch them
```

End-to-end specs live in `tests/e2e/` and cover the basics: the service grid
renders, search filters it, navigation and shortcuts switch pages. They drive a
real browser, so they are kept out of `make qa` — CI runs them as their own step.

`tests/bdd/` holds the same kind of coverage written as Gherkin for Cucumber-JS:
`features/` are the scenarios, `steps/` binds each line to Playwright, and
`support/` starts the app and hands every scenario its own browser context.
Both runners drive the same browser — Cucumber exists for scenarios that someone
outside the code has to read.
In CI their report is published to reports.cucumber.io (the link is in the
"Feature tests" log for 24 hours, and commented on a PR whose feature tests
failed) and kept 14 days as the run's `cucumber-report` artifact.

## Adding a service

1. Add an entry to `src/features/status-page/services.ts`
2. Drop a 20×20 SVG logo in `public/icons/<name>.svg`
3. Set `section: 'homelab'` to put it in the Homelab section instead of External Services

## Access (Tailscale)

Nginx listens on `0.0.0.0:8080` for LAN access. Tailscale `serve` additionally proxies it over HTTPS on the tailnet so remote clients get a clean URL with no port and a valid cert. Runs alongside the Cloudflare Tunnel — handy for comparing latency between the two paths.

One-time setup (by admin user with sudo) — grant the `containers` user permission to run `tailscale serve` without sudo:

```bash
sudo tailscale set --operator=containers
```

Then on the Pi:

```bash
make serve         # publish over tailnet HTTPS
make serve-status  # show current serve config
make unserve       # stop publishing
```

UI:

- LAN: `http://<pi-host>:8080`
- Tailscale (HTTPS, no port): `https://<pi-host>.<tailnet>.ts.net/dashboard/`
- Cloudflare Tunnel: existing subdomain

### Runtime base path (`BASE_PATH`)

The image is path-agnostic: assets are built with relative URLs and the SPA reads its mount point from `window.__BASE_PATH__`, which nginx rewrites at container start from the `BASE_PATH` env var.

```bash
# default — serve at root
docker compose up -d

# mount under /dashboard/ (matches `make serve` above)
BASE_PATH=/dashboard/ docker compose up -d
```

The trailing slash matters. The router basepath, asset URLs (`<Img>` component), and proxy fetch paths all derive from this value, so a single image can be repointed without rebuilding. Upstream proxies (tailscale, cloudflare) must either preserve or strip the prefix consistently with what `BASE_PATH` is set to.

### Tailnet links (`TAILNET`)

Grafana and YT Archive are linked as `https://<service>.<TAILNET>/`. The repo is public, so the suffix is set at container start: `make up` reads it from `tailscale status`. With plain `docker compose`, export `TAILNET` yourself, or the links are the bare service names.

## Ports

| Port          | Container | Notes                                     |
| ------------- | --------- | ----------------------------------------- |
| 8080          | 8080      | nginx as non-root (LAN)                   |
| 443 (tailnet) | —         | `tailscale serve` → 8080 at `/dashboard/` |
