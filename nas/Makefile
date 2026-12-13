.PHONY: test
test: ## shellcheck the scripts and run every *.test.sh (no Pi needed)
	@shellcheck $$(git ls-files '*.sh')
	@rc=0; for t in $$(git ls-files '*.test.sh'); do echo "== $$t"; "./$$t" || { echo "FAIL $$t"; rc=1; }; done; exit $$rc
