# `-include ../pi-deploy.mk`, after pi.mk, in an app that says how the Pi picks new files up
# (APPLY). The others have no deploy: `make up` alone leaves a mounted config or a locally
# built image as it was.
.PHONY: deploy
deploy: ## what main holds, onto the Pi: preview, then CONFIRM=yes to copy and apply
	@../.cli/deploy/pi-deploy.sh "$(notdir $(CURDIR))" "$(PI)" "$(PI_DIR)" "$(APPLY)"
