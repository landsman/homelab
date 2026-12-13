.DEFAULT_GOAL := test

.PHONY: test
test: ## the checks of both runners (no box, no Mac needed)
	@$(MAKE) --no-print-directory -C linux test
	@$(MAKE) --no-print-directory -C macos test
