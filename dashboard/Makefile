.DEFAULT_GOAL := help

IMAGE          := homelab-dashboard
REGISTRY_IMAGE ?= ghcr.io/landsman/homelab-dashboard
TAG            ?= latest
# this box's MagicDNS suffix, empty without tailscale
TAILNET        ?= $(shell tailscale status --json 2>/dev/null | sed -n 's/.*"MagicDNSSuffix": *"\([^"]*\)".*/\1/p' | head -1)
export TAILNET
PLATFORM       := linux/arm64
GIT_SHA        ?= $(shell git rev-parse --short HEAD)

.PHONY: help
help: ## show this help
	@awk 'BEGIN {FS = ":.*##"; print "usage: make <target>\n"} \
		/^##@/ { printf "\n\033[1m%s:\033[0m\n", substr($$0, 5); next } \
		/^[a-zA-Z0-9_.-]+:.*##/ { printf "  \033[36m%-22s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

##@ Development
.PHONY: install lock-regen dev dev-docker build
install: ## install deps
	npm ci

lock-regen: ## regenerate package-lock.json with all-platform optional native deps (uses linux docker)
	rm -f package-lock.json
	docker run --rm -v "$$PWD":/app -w /app node:20-alpine \
		sh -c "rm -rf node_modules && npm install --include=optional --no-audit"
	@echo "✓ lockfile regenerated; run 'make install' to refresh local node_modules"

dev: ## start local dev server (hot reload)
	npm run dev

dev-docker: ## build + start Docker container (IP endpoints) then launch dev server
	docker compose up -d --build
	npm run dev

build: ## build static assets into dist/
	npm run build

##@ Checks
.PHONY: typecheck lint lint-fix shellcheck test browser e2e-deps e2e e2e-head bdd format format-check qa
typecheck: ## run TypeScript type checker
	npm run typecheck

lint: ## run oxlint (includes filename-case check)
	npm run lint

lint-fix: ## auto-fix oxlint issues
	npm run lint:fix

shellcheck: ## run ShellCheck on docker/ and tests/deploy/ shell scripts
	shellcheck docker/*.sh tests/deploy/*.sh

test: ## run unit tests
	npm test
	sh tests/deploy/run.sh

browser: ## install the Playwright browser if it is missing
	npx playwright install chromium

e2e-deps: ## the browser plus its system libraries — what a fresh CI runner needs
	npx playwright install --with-deps chromium

e2e: browser ## run Playwright end-to-end tests (starts the dev server itself)
	npm run test:e2e

# One worker, one window, a pause between actions — otherwise it is six Chromes
# racing each other too fast to read. SLOW_MO also turns on the on-screen label
# naming the running test (see tests/e2e/fixture.ts).
SLOW_MO ?= 900

e2e-head: browser ## same in one visible browser at watchable speed (SLOW_MO=ms, ARGS="--debug")
	SLOW_MO=$(SLOW_MO) npm run test:e2e -- --headed --workers=1 $(ARGS)

bdd: browser ## run the Cucumber feature files (HEADED=1 SLOW_MO=500 to watch them)
	npm run test:bdd

format: ## format all files with oxfmt (config in the repo root .oxfmtrc.json)
	npm run format:fix

format-check: ## check formatting without writing
	npm run format

qa: shellcheck ## run all quality checks (typecheck, format, lint, shellcheck, test)
	npm run typecheck
	npm run format
	npm run lint
	npm test
	sh tests/deploy/run.sh

##@ Preview and cleanup
.PHONY: preview clean
preview: build ## build then preview the production build locally
	npm run preview -- --port 4173

clean: ## remove dist/ and node_modules/
	rm -rf dist node_modules

##@ Release
.PHONY: docker-build ci-release
docker-build: ## build Docker image for Raspberry Pi (linux/arm64)
	docker compose build

ci-release: ## build linux/arm64 image and push to registry (set REGISTRY_IMAGE and GIT_SHA)
	docker buildx build \
		--platform $(PLATFORM) \
		--file docker/Dockerfile \
		--tag $(REGISTRY_IMAGE):$(TAG) \
		--tag $(REGISTRY_IMAGE):$(GIT_SHA) \
		--push \
		.

##@ Container
.PHONY: run stop up down logs
run: ## build and start via Docker Compose
	docker compose up -d --build

stop: ## stop the running container
	docker compose stop

up: ## run the container locally on PORT (default: 8080)
	REGISTRY_IMAGE=$(REGISTRY_IMAGE) TAG=$(TAG) docker compose up -d

down: ## stop and remove Compose containers
	docker compose down

logs: ## follow Compose logs
	docker compose logs -f

##@ Tailnet
.PHONY: serve unserve serve-status
LOCAL_PORT ?= 8080
SERVE_PATH ?= /dashboard

# Requires one-time `sudo tailscale set --operator=containers` so this user
# can run `tailscale serve` without sudo.
serve: ## publish over tailnet HTTPS at $(SERVE_PATH)
	tailscale serve --bg --https=443 --set-path=$(SERVE_PATH) http://localhost:$(LOCAL_PORT)

unserve: ## stop publishing over tailnet
	tailscale serve --https=443 --set-path=$(SERVE_PATH) off

serve-status: ## show current tailscale serve config
	tailscale serve status

APPLY = docker compose pull -q && make up
# the Pi runs the image CI built, so it needs no source. Right after a merge, wait for
# the dashboard cd run, or this pulls the previous image
export ONLY = dashboard/Makefile dashboard/compose.yml
-include ../pi.mk
-include ../pi-deploy.mk
