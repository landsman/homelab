.DEFAULT_GOAL := help

# Where the zoo stack runs and where its releases come from is read by zoo.sh: ZOO_BOX, ZOO_REPO.
SHELLCHECK ?= mise exec shellcheck -- shellcheck

.PHONY: help
help: ## show this help
	@awk 'BEGIN {FS = ":.*##"; print "usage: make <target>\n"} \
		/^##@/ { printf "\n\033[1m%s:\033[0m\n", substr($$0, 5); next } \
		/^[a-zA-Z0-9_.-]+:.*##/ { printf "  \033[36m%-22s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

##@ On the box, once
.PHONY: bootstrap secrets
bootstrap: ## prepare the box: folders, helpers, backup timer (needs ZOO_AGE_RECIPIENT)
	./zoo.sh bootstrap

secrets: ## write the secrets from 1Password to the box (needs ZOO_OP_VAULT)
	./zoo.sh secrets

##@ A release
.PHONY: deploy rollback status restore-drill
deploy: ## roll the box to a release: make deploy TAG=v0.1.0
	@test -n "$(TAG)" || (echo "usage: make deploy TAG=v0.1.0" && exit 2)
	./zoo.sh deploy $(TAG)

rollback: ## roll the box to the image before the current one
	./zoo.sh rollback

status: ## what runs on the box
	./zoo.sh status

restore-drill: ## monthly: restore the newest dump into a throwaway database, here
	./zoo.sh restore-drill

##@ Checks
.PHONY: lint test ci
lint: ## shellcheck every script here
	$(SHELLCHECK) *.sh box/*.sh

test: ## run every test, stubs only
	@rc=0; for t in $$(git ls-files '*.test.sh'); do echo "== $$t"; "./$$t" </dev/null || { echo "FAIL $$t"; rc=1; }; done; exit $$rc

ci: lint test ## what CI runs
