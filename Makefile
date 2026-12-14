.DEFAULT_GOAL := help

# The scripts that are not an app of their own. The apps (dashboard, insuit, ip-service)
# have their own Makefile, package.json and checks; .oxfmtrc.json here is shared by all.
SCRIPTS := authelia nas .cli

.PHONY: help
help: ## show this help
	@awk 'BEGIN {FS = ":.*##"; print "usage: make <target>\n"} \
		/^##@/ { printf "\n\033[1m%s:\033[0m\n", substr($$0, 5); next } \
		/^[a-zA-Z0-9_.-]+:.*##/ { printf "  \033[36m%-22s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

##@ Scripts outside the apps
.PHONY: install format format-check lint typecheck test qa
install: ## install the Bun types, oxfmt and oxlint
	@bun install --frozen-lockfile --ignore-scripts >/dev/null

format: install ## format the scripts with oxfmt
	@bun x oxfmt $(SCRIPTS)

format-check: install ## fail on a script oxfmt would change
	@bun x oxfmt --check $(SCRIPTS)

lint: install ## lint the scripts with oxlint
	@bun x oxlint $(SCRIPTS)

typecheck: install ## type-check the scripts
	@bun check --no-pretty $(SCRIPTS)

test: install ## run the scripts' tests
	@bun test $(addprefix ./,$(SCRIPTS))

qa: format-check lint typecheck test ## everything CI runs on the scripts

##@ Migrations on the boxes
.PHONY: migrate
# The Pi unless told otherwise. Every box gets every migration; each says which boxes run it.
# They land in the ssh user's home, so always the same user per box: containers on the Pi,
# root on the pollos boxes. Another user would keep its own record and run them all again.
BOX ?= containers@nas.local

migrate: ## copy the migrations to BOX (default the Pi) and run the ones it has not run yet
	git ls-files -z .cli/migrations ':!*.test.ts' | rsync -a --from0 --files-from=- ./ $(BOX):
	ssh $(BOX) 'bun .cli/migrations/tool/migrate.ts run'

##@ The Pi
.PHONY: nas-disk-health
nas-disk-health: ## check the NVMe drives, the RAID and the SD card of BOX (needs nas/sudoers.d/disk-health installed once)
	scp -q nas/cli/disk-health.ts $(BOX):/tmp/disk-health.ts
	ssh $(BOX) 'bun /tmp/disk-health.ts'

##@ zoo, the pet app backend on a pollos box
.PHONY: zoo-bootstrap zoo-secrets zoo-deploy zoo-rollback zoo-status zoo-restore-drill
zoo-bootstrap: ## prepare the box, once (zoo/README.md)
	@$(MAKE) -s -C zoo bootstrap

zoo-secrets: ## write the secrets from 1Password to the box
	@$(MAKE) -s -C zoo secrets

zoo-deploy: ## roll the box to a release: make zoo-deploy TAG=v0.1.0
	@$(MAKE) -s -C zoo deploy TAG=$(TAG)

zoo-rollback: ## roll the box to the image before the current one
	@$(MAKE) -s -C zoo rollback

zoo-status: ## what runs on the box
	@$(MAKE) -s -C zoo status

zoo-restore-drill: ## monthly, here: restore the newest dump into a throwaway database
	@$(MAKE) -s -C zoo restore-drill
