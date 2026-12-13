.DEFAULT_GOAL := test

.PHONY: test
test: ## shellcheck the script and run its test (no Mac needed)
	@shellcheck install.sh install.test.sh
	@./install.test.sh
