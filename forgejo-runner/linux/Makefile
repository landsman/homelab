.DEFAULT_GOAL := help

.PHONY: help
help: ## show this help
	@awk 'BEGIN {FS = ":.*##"; print "usage: make <target>\n"} \
		/^##@/ { printf "\n\033[1m%s:\033[0m\n", substr($$0, 5); next } \
		/^[a-zA-Z0-9_.-]+:.*##/ { printf "  \033[36m%-22s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

##@ Setup on a box
.PHONY: rsync config config-deploy prepare cache
# No default host: there is more than one runner box, and pushing to the wrong
# one is silent.
rsync: ## copy this dir to a box (asks for it, or HOST=walter.pollos)
	@host="$(HOST)"; \
	[ -n "$$host" ] || { printf 'Host (jesse.pollos, walter.pollos, saul.pollos): '; read -r host; }; \
	[ -n "$$host" ] || { echo "No host given."; exit 1; }; \
	git ls-files -z . | rsync -av --from0 --files-from=- ./ "$$host":forgejo-runner/

config: ## copy the example config to runner/config.yml (run on the box, first time)
	@[ -f runner/config.yml ] || cp runner/config.example.yml runner/config.yml
	@echo "runner/config.yml ready — edit it and fill the UUID/Token"

config-deploy: ## same, for a box that takes deploy jobs and nothing else (README: Deploy runner)
	@[ -f runner/config.yml ] || sed -e 's/capacity: 2/capacity: 1/' -e '/"ubuntu-latest:/d' -e '/"self-hosted:host"/d' -e 's|^\( *\)- "<box>:\(.*\)"|\1- "deploy:\2"\n\1- "<box>:\2"|' runner/config.example.yml > runner/config.yml
	@echo "runner/config.yml ready — edit it and fill the UUID/Token"

prepare: ## chown data + set DOCKER_GID in .env, keeping its other keys (run on the box)
	mkdir -p data/.cache
	sudo chown -R 1001:1001 data
	chmod 775 data/.cache
	chmod g+s data/.cache
	@touch .env && grep -v '^DOCKER_GID=' .env > .env.tmp; \
		printf 'DOCKER_GID=%s\n' "$$(getent group docker | cut -d: -f3)" >> .env.tmp && mv .env.tmp .env
	@echo "Wrote .env with DOCKER_GID=$$(grep DOCKER_GID .env | cut -d= -f2)"
	@$(MAKE) --no-print-directory cache

# Deliberately outside data/, which is chowned to the runner's uid. Job
# containers run as root and write here, so keeping the two apart avoids a
# directory owned by two users for two reasons.
CACHE_DIR = /home/ansible/forgejo-runner

cache: ## create the job caches (mise toolchains, Gradle) and check the path
	@mkdir -p cache/mise cache/gradle
	@if [ "$(CURDIR)" != "$(CACHE_DIR)" ]; then \
		echo; \
		echo "WARNING: runner/config.example.yml mounts caches from $(CACHE_DIR),"; \
		echo "         but this checkout is at $(CURDIR)."; \
		echo "         Fix container.options in runner/config.yml, or the caches"; \
		echo "         will be written somewhere nothing reads them."; \
		echo; \
	else \
		echo "Job caches ready under $(CURDIR)/cache — matches the config."; \
	fi

##@ Runner
.PHONY: up restart cleanup down logs status register qemu mirror-check
up: ## start the runner, then check that it fetches actions over the tailnet
	docker compose up -d
	@sleep 3
	@$(MAKE) --no-print-directory mirror-check || true

# A box without FORGEJO_INTERNAL_URL still works: the git wrapper passes everything
# through, so every mirror fetch goes out through Cloudflare and nothing says so
# until one of them times out. saul ran like that from 2026-11-02 to 2026-12-15 and
# a deploy failed on it, so `up` now says it out loud.
mirror-check: ## fail when the runner would fetch the mirrored actions through Cloudflare
	@url=$$(docker compose exec -T runner git --no-replace-objects ls-remote --get-url https://git.insuit.cz/tools-mirror/checkout); \
	if [ "$$url" = "https://git.insuit.cz/tools-mirror/checkout" ]; then \
		echo "WARNING: FORGEJO_INTERNAL_URL is not set in .env, so the mirrored actions are fetched through Cloudflare."; \
		echo "         Set it to this tailnet's forge name and run: docker compose up -d   (README: Fetching actions over the tailnet)"; \
		exit 1; \
	fi; echo "Mirrored actions are fetched from $$url"

# `make up` does not apply a runner/config.yml change. compose only recreates a
# container when the *service definition* changes, and the config is a bind mount
# the daemon reads once at startup — so `up` reports "Running" and nothing has
# happened. `restart` is the one that picks it up, and it refuses while a job is
# in flight, because a restart takes the job container with it and the workflow
# then reports a failure that has nothing to do with the code.

restart: ## restart the runner to pick up runner/config.yml changes
	@n=$$(docker ps --filter name=WORKFLOW -q | wc -l | tr -d ' '); \
	if [ "$$n" != "0" ]; then \
		echo "$$n job container(s) running — a restart kills them mid-job:"; \
		docker ps --filter name=WORKFLOW --format '  {{.Names}}  {{.Status}}'; \
		echo "Wait for them to finish, then run this again."; \
		exit 1; \
	fi
	docker compose restart

cleanup: ## free the disk now if under CLEANUP_MIN_FREE % (40 unless .env says) (the cleanup service does it after every job)
	docker compose exec cleanup cleanup.sh once

down: ## stop the runner
	docker compose down

logs: ## follow runner logs
	docker compose logs -f

status: ## show runner container state
	docker compose ps

register: ## print registration steps (config-based, Forgejo 16)
	@echo "1. Forgejo UI -> Settings -> Actions -> Runners -> Create new runner"
	@echo "2. Fill the UUID and Token into runner/config.yml -> server.connections.forgejo"
	@echo "3. make rsync && ssh <host> 'cd forgejo-runner && make prepare && make up'"
	@echo "   (later config edits need 'make restart', not 'make up')"

qemu: ## register multiarch binfmt once (for cross-arch image builds)
	docker run --rm --privileged multiarch/qemu-user-static --reset -p yes

##@ Checks
.PHONY: test
test: ## shellcheck the scripts and run their tests (no box needed)
	@shellcheck runner/git runner/git.test.sh deploy.sh deploy.test.sh cleanup.sh cleanup.test.sh
	@./runner/git.test.sh
	@./deploy.test.sh
	@./cleanup.test.sh

##@ Deploy
.PHONY: deploy
deploy: ## roll this folder out to boxes: copy, restart once idle, check (asks, or HOSTS="jesse.pollos walter.pollos")
	@hosts="$(HOSTS)"; \
	[ -n "$$hosts" ] || { printf 'Hosts (jesse.pollos walter.pollos saul.pollos): '; read -r hosts; }; \
	[ -n "$$hosts" ] || { echo "No host given."; exit 1; }; \
	./deploy.sh $$hosts
