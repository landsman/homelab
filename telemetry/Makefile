.DEFAULT_GOAL := help

.PHONY: help
help: ## show this help
	@awk 'BEGIN {FS = ":.*##"; print "usage: make <target>\n"} \
		/^##@/ { printf "\n\033[1m%s:\033[0m\n", substr($$0, 5); next } \
		/^[a-zA-Z0-9_.-]+:.*##/ { printf "  \033[36m%-22s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

# grafana.com /api/dashboards/1860; bump the revision to update it. The
# revision is in the file name, so only a new one makes make up fetch again.
NODE_EXPORTER_FULL_REVISION := 45
NODE_EXPORTER_FULL := grafana/dashboards/node-exporter-full.$(NODE_EXPORTER_FULL_REVISION).json

# a recipe cut off halfway leaves no target that make would take as up to date
.DELETE_ON_ERROR:

##@ Run
.PHONY: up down restart logs ps
# a warning, not a failure, on a box where the name cannot be published yet
up: $(NODE_EXPORTER_FULL) ## start all services, and publish Grafana's tailnet name
	docker compose up -d
	@$(MAKE) --no-print-directory serve || echo "warning: $(SERVICE) or $(INTAKE) is not published, see README"

down: ## stop all services
	docker compose down

restart: ## restart all services, keeping their environment
	docker compose restart

.PHONY: config-check
config-check: ## refuse a Prometheus config, scrape files of other repositories included, before a restart meets it
	docker compose run --rm --no-deps --entrypoint promtool prometheus check config /etc/prometheus/prometheus.yml

logs: ## follow logs from all services
	docker compose logs -f

ps: ## show running containers
	docker compose ps

# tagged homelab too, so the other dashboards' links list it. The old revision
# goes: Grafana would load both under one uid.
$(NODE_EXPORTER_FULL):
	curl -fsSL -o $@.tmp https://grafana.com/api/dashboards/1860/revisions/$(NODE_EXPORTER_FULL_REVISION)/download
	jq '.tags += ["homelab"]' $@.tmp > $@
	rm -f $@.tmp $(filter-out $@,$(wildcard grafana/dashboards/node-exporter-full*.json))

##@ Tailnet
SERVICE ?= svc:grafana
# the intake (intake/README.md), a path per tenant: serve strips it, so the intake sees /v1/metrics and /v1/logs
INTAKE ?= svc:zoo-intake

.PHONY: serve unserve serve-status
# the service itself is declared in ../pollos/infra/tailscale.tf
serve: ## publish Grafana as https://grafana.<tailnet>, and the intake as https://zoo-intake.<tailnet>/zoo-beta/
	tailscale serve --service=$(SERVICE) --bg --https=443 http://127.0.0.1:3211
	-tailscale serve clear $(INTAKE)
	tailscale serve --service=$(INTAKE) --bg --https=443 --set-path=/zoo-beta http://127.0.0.1:3216

unserve: ## stop publishing them
	-tailscale serve --service=$(SERVICE) --https=443 off
	-tailscale serve --service=$(INTAKE) --https=443 off

serve-status: ## show what tailscale serves
	tailscale serve status

##@ Heartbeat
LOG ?= $(HOME)/logs/telemetry-heartbeat.log

.PHONY: dashboard-preview
dashboard-preview: ## these dashboards in a throwaway Grafana here, on the Pi's data (PI=<ssh host>)
	@./dashboard-preview/dashboard-preview.sh "$(PI)" "$(PI_DIR)"

# the boxes are listed in ../pollos/README.md ("HW"), each as <name>.pollos
.PHONY: hosts-install
hosts-install: ## install or update node-exporter and smart-health on hosts, from this checkout (HOSTS="<box>.pollos ...")
	@[ -n "$(HOSTS)" ] || { echo 'set HOSTS, every box of ../pollos/README.md as <name>.pollos'; exit 1; }
	@./host/install-hosts.sh $(HOSTS)

.PHONY: cron-install
cron-install: ## ping Better Stack every minute while the stack is healthy, and report its storage alerts
	@test -s heartbeat.url || { echo "put the heartbeat URL in heartbeat.url first, see README"; exit 1; }
	@test -s alerts.url || { echo "put the alerts heartbeat URL in alerts.url first, see README"; exit 1; }
	@mkdir -p $(dir $(LOG))
	@crontab -l 2>/dev/null | grep -qF "$(CURDIR)/heartbeat.sh" \
		&& echo "cron job already installed" \
		|| { (crontab -l 2>/dev/null; echo "* * * * * $(CURDIR)/heartbeat.sh >> $(LOG) 2>&1") | crontab - && echo "cron job installed"; }

##@ Checks
.PHONY: lint test check
# CI has no mise and passes SHELLCHECK=shellcheck, the runner's own.
SHELLCHECK ?= mise exec shellcheck -- shellcheck
lint: ## shellcheck every script
	$(SHELLCHECK) $$(git ls-files '*.sh')

check: ## parse every config the stack loads, with the pinned images (needs docker)
	./check.sh

test: ## run every *.test.sh (on Linux: they use GNU sed)
	@rc=0; for t in $$(git ls-files '*.test.sh'); do echo "== $$t"; "./$$t" || { echo "FAIL $$t"; rc=1; }; done; exit $$rc

##@ Data
.PHONY: destroy
destroy: ## stop all services, remove images, and delete all metrics and logs (needs CONFIRM=yes)
	@test "$(CONFIRM)" = yes || { echo "deletes every metric and log; run make destroy CONFIRM=yes"; exit 1; }
	docker compose down --rmi all --volumes --remove-orphans

##@ Gateway
.PHONY: credentials
credentials: ## on the Pi: a password for every user of gateway/users.txt that has none, and the files built from them
	./gateway/credentials.sh

# credentials first: the gateway, Prometheus and the callers cannot start without their files, and it keeps passwords
APPLY = make credentials && make config-check && make up && make restart
# heartbeat.sh stops pinging without alerts.url, and a new copy of it would arrive first; make credentials
# refuses without a tenant's token (intake/README.md), and would stop the deploy after the copy
export NEEDS = .env heartbeat.url alerts.url secrets/intake/zoo-beta.token
-include ../pi.mk
-include ../pi-deploy.mk
