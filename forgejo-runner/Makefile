.DEFAULT_GOAL := help

.PHONY: help
help: ## show this help
	@awk 'BEGIN {FS = ":.*##"; print "usage: make <target>\n"} \
		/^[a-zA-Z0-9_.-]+:.*##/ { printf "  \033[36m%-8s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)
	@echo
	@echo "  The box targets (rsync, deploy, up, logs) are in linux/, the Mac's in macos/: make -C linux help"

.PHONY: test
test: ## the checks of every platform (no box, no Mac needed)
	@$(MAKE) --no-print-directory -C linux test
	@$(MAKE) --no-print-directory -C macos test
