# Project Rules for Coding Agents

## Stack
- **dashboard**: Vite + React + TypeScript + Tailwind CSS
- Always use **TypeScript** — never plain JS for new code
- Use `make` targets, never raw `npm` commands — see `dashboard/Makefile` for all targets
- Run `make typecheck` to verify types, `make format` to format after edits
- Common targets: `make dev`, `make build`, `make qa`, `make docker-build`, `make typecheck`

## Routing (TanStack Router — file-based)
- Routes live in `src/routes/` — the Vite plugin auto-generates `src/routeTree.gen.ts` at build/dev time; never edit that file manually
- `src/routes/__root.tsx` — root layout (Header, Footer, ConfigModal); shared across all pages
- `src/routes/index.tsx` — home page (`/`), service shortcut grid
- `src/routes/status.tsx` — status monitor (`/status`), existing status cards
- Router is registered in `main.tsx` via `createRouter` + `RouterProvider`; type registration via `declare module '@tanstack/react-router'`
- Use `<Link to="/">` for navigation — paths are type-checked at compile time
- Use `useRouterState({ select: s => s.location.pathname })` to read current path

## Hotkeys (`@tanstack/hotkeys`)
- `@tanstack/hotkeys` is framework-agnostic — use the `useHotkey` wrapper at `src/app/hooks/use-hotkey.ts`
- `useHotkey(key, handler)` registers via `HotkeyManager` singleton and cleans up on unmount
- Home page services define a `shortcut` field in `src/features/home/services.ts`; rendered as `<kbd>` hints on cards
- Cast user-supplied strings to `Hotkey` type when calling `manager.register(key as Hotkey, ...)`

## Home page (`src/features/home/`)
- `services.ts` — `HOME_CATEGORIES` array of `{ label, services[] }` where each service has `name`, `url`, optional `icon` (resolves to `/icons/services/<icon>.svg`), optional `shortcut`
- `home-page.tsx` — renders category sections with a responsive `grid` (auto-fill, 100–120 px columns); falls back to initial letter if no icon SVG exists
- To add a service: add an entry to `HOME_CATEGORIES` in `services.ts`; add its SVG to `public/icons/services/` if needed

## Code style
- Keep solutions minimal — don't add features, refactors, or comments beyond what was asked
- No docstrings or type annotations on unchanged code
- Prefer editing existing files over creating new ones
- After editing files, run `make format` in the project you changed

## Tests (`dashboard/`)
- **Every new user-facing feature ships with both a Cucumber scenario and an e2e spec** — a scenario in `tests/bdd/features/*.feature` saying what the feature is for, and a Playwright spec in `tests/e2e/<area>/` pinning the behaviour down. Not one or the other, and not "later"
- Areas are `home/`, `status/` and `common/` (header, navigation, anything shared)
- Specs import `test`/`expect` from `tests/e2e/fixture.ts`, never straight from `@playwright/test` — the fixture draws the on-screen label `make e2e-head` runs on
- Locate by role, label or placeholder; paths come from `ROUTES` (`@/app/routes`), never a literal `/status`
- Reuse a Cucumber step before writing a near-duplicate — the step file is the vocabulary, a second phrasing of the same action splits it
- A test never reaches the network: the status specs abort every request off localhost, so a suite result never depends on GitHub being up
- Pure logic (a filter, a formatter) gets a vitest test in `tests/` as well — it runs in milliseconds and says which function broke
- Before pushing: `make test`, `make e2e`, `make bdd`. `make e2e-head` to watch a failure happen

## SVG icons
- Brand/service logos go in `public/icons/<name>.svg` (20×20 viewBox) so the browser can cache them
- UI icons that need `currentColor` (chevron, refresh, settings gear, etc.) stay inline in JSX — moving them to `<img>` breaks color theming
- Icon filename defaults to `service.name.toLowerCase()`; override with `icon` field on the `Service` object

## Status page services (`services.ts`)
- Supported platforms: `atlassian` | `statusio` | `instatus` | `google-workspace`
- `atlassian` — fetch `/api/v2/summary.json`
- `statusio` — requires `statusioId`; fetch `https://api.status.io/1.0/status/<id>`
- `instatus` — fetch `/summary.json` + `/components.json`
- `google-workspace` — fetch `https://www.google.com/appsstatus/dashboard/incidents.json`
- Before adding a service, verify the platform by checking network requests on the status page
- Sections: `'external'` (default) | `'homelab'`

## UI patterns
- Tooltips: use `<Tooltip>` from `src/app/components/tooltip.tsx` — supports `placement="top" | "bottom"`; black bg, white text, arrow pointer
- Accordion sections: full-width clickable button with `aria-expanded` + `aria-controls` / `role="region"` + `aria-labelledby`
- Drag-and-drop: `@dnd-kit/sortable` with `rectSortingStrategy`; order persisted to `localStorage`
- Collapse state persisted to `localStorage`
- Layout: CSS `columns-[320px]` (masonry) within each section — not a fixed grid

## Accessibility
- Decorative SVGs get `aria-hidden="true"`
- Interactive elements need `aria-label` when icon-only
- Modal closable with ESC key via `useEffect` keydown listener
- Tooltips on truncated text and interactive controls

## New services
- Every new service must claim a **unique host port** — check `.docs/PORTS.md` before choosing, pick the next free one
- Add the new port to `.docs/PORTS.md` and to the service's own README under `## Ports`
- Suggest exposing the service via a new Cloudflare Zero Trust Tunnel subdomain pointing at `http://<pi-host>:<port>` — remind the user to add it under **Published application routes** on the tunnel in the Cloudflare dashboard (Zero Trust → Networks → Tunnels)

## The Pi's disks (`nas/`)
- To check the NVMe drives, the RAID and the SD card, run `make nas-disk-health` (`BOX=<user>@<host>` if `nas.local` does not resolve). It copies `nas/cli/disk-health.ts` to the Pi and runs it as `containers`; exit 0 is healthy, 1 needs attention, 2 is an argument. Read the table and the problem lines under it, and report them; the thresholds are in the script
- NVMe SMART needs root, which `containers` gets through `nas/sudoers.d/disk-health`: two exact `nvme smart-log` commands, nothing else. If a drive says `sudo: a password is required`, the rule is not installed on that box (the command is in `nas/README.md`, "Disk health"); say so, never switch to an account with unrestricted sudo to get around it
- A failed read, a missing drive and an unreadable `dmesg` are failures by design, so a FAIL is not a flaky check: find the cause before rerunning
- The check only reads. Anything that changes a disk, the RAID or sudo rules on the Pi is a change in this repo first, then run by the user
- Test it with `make test`; its stubs of `nvme`, `sudo` and `dmesg` need no Pi. Change a decision in the script and its test in the same commit

## Blog posts (`insuit/content/blog/`)
- A post's pictures and other files lie beside its `.mdx`, in `content/blog/<year>/`, never in `public/` and never as a symlink. Name them after the post: `<slug>.jpg`, `<slug>-<what>.jpg` for more
- The address has no year: `content/blog/2023/<slug>.jpg` is `/assets/blog/<slug>.jpg`, in the front matter (`image:`) and in the text alike. `vite/post-pictures.ts` puts them there and takes `.jpg`, `.png` and `.webp`; another type is added to it first
- Commit only a picture we made, or one whose licence allows it, with its author credited in the caption. No known author or licence: leave it out and say so
- Somebody else's picture without such a licence is never committed: `<YouTube>` and `<PhotoHint>` fetch theirs at build time, and `<Instagram blur>` holds a 32×18 hint
- The rest of a post's format is in `insuit/README.md`, "Writing a post"

## Telemetry (`telemetry/`)
- Prometheus, Loki and Grafana for every host's hardware, the Pi's containers and their logs. Read `telemetry/README.md` first: "Why these parts" says what each component is for, the diagram shows the trust boundary
- Prometheus, Loki and node-exporter have no login, so they bind loopback or the Tailscale address only; a new port is never published on the LAN, and a container never gets the Docker socket (only the socket proxy has it)
- Dashboards are committed JSON in `telemetry/grafana/dashboards/`; change them as the README's "Changing a dashboard" says, never only in the Grafana UI
- Host scripts in `telemetry/host/` run as `sudo sh` (dash on the Pi): POSIX sh, and each has a `.test.sh`. `make lint`, `make test` and `make check` in `telemetry/` are what CI runs; `make test` needs GNU sed and a non-root user
- A new image or plugin is pinned and held back by the 7-day cooldown in Dependabot and Renovate

## Deployment
- Docker: multi-stage build (`node:20-alpine` → `nginx:alpine`)
- Target: `linux/arm64` (Raspberry Pi)
- `make docker-build` to build the image
- GitHub Actions: `.github/workflows/dashboard-build.yml`

## Skills

Skills live in `.agents/skills/<name>/SKILL.md` — the neutral path, read by both
Codex and opencode. `.claude/skills` is a symlink to that directory so Claude
Code finds the same files; don't "fix" it into a real folder, that splits the
skills in two.

## Pull requests & Claude review
- Never commit or push to `main` — always branch + PR, squash-merge (e.g. `gh pr merge <n> --squash --delete-branch`)
- Reviews come from Anthropic's managed **Code Review** (Claude GitHub App). Gemini Code Assist is no longer used — never comment `/gemini review`
- Reviews run automatically per the repo's Review Behavior setting. To request one explicitly, post a top-level PR comment: `@claude review` (single run) or `@claude review always` (subscribe the PR to every push)
- Findings land as inline comments tagged 🔴 Important / 🟡 Nit / 🟣 Pre-existing, plus a `Claude Code Review` check run. The check never blocks merge
- **Replying to an inline finding does not notify Claude.** To act on one, fix the code and push — a push-triggered re-review resolves the thread itself. Resolve a thread by hand only when rejecting a finding, and say why in the reply
- Repo-wide review tuning lives in `REVIEW.md` at the root; it outranks `CLAUDE.md` for review behaviour
- Once findings are addressed and CI is green, squash-merge
