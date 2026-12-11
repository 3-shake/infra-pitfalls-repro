# mise exec loads the pinned tools and the settings in mise.toml, so every
# AWS call goes to Floci and kubectl / helm see only its EKS cluster.
RUN := mise exec --
CASES := $(notdir $(wildcard cases/*))

.PHONY: up down reset verify verify-all list check-secrets hooks

up:
	$(RUN) ./scripts/floci.sh up
	$(RUN) ./scripts/eks.sh up

down:
	$(RUN) ./scripts/eks.sh down
	$(RUN) ./scripts/floci.sh down

reset: down up

list:
	@printf '%s\n' $(CASES)

verify:
	@test -n "$(CASE)" || { echo "usage: make verify CASE=<CASE_NAME> (see make list)" >&2; exit 2; }
	@test -d "cases/$(CASE)" || { echo "no such case: $(CASE) (see make list)" >&2; exit 2; }
	$(RUN) bash cases/$(CASE)/verify.sh

verify-all: reset
	@for c in $(CASES); do $(RUN) bash cases/$$c/verify.sh || exit 1; done
	@echo "all cases passed: $(CASES)"

# Scan every commit, then the staged and the unstaged changes, with the
# rules in .gitleaks.toml.
check-secrets:
	$(RUN) gitleaks git --log-opts=--all --redact --no-banner
	$(RUN) gitleaks git --pre-commit --staged --redact --no-banner
	$(RUN) gitleaks git --pre-commit --redact --no-banner

# Run the staged scan before every commit in this clone.
hooks:
	git config core.hooksPath .githooks
