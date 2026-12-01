# Common commands. `make` or `make help` lists them.
# After `git clone ... && cd Assistant`: `make install`, fill in .env, `make test`.

PYTHON := .venv/bin/python
UNITS  := $(HOME)/.config/systemd/user

.PHONY: help install test chat web brief login backup backups restore update services

help: ## List the commands
	@grep -E '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  make %-9s %s\n", $$1, $$2}'

install: .venv .env .git/hooks/pre-commit ## Python env, dependencies, .env (never overwritten), secret check
	@echo "Done. Fill in .env (docs/INSTALL.md), then: make test"

# Rebuilt when pyproject.toml (the dependencies) changes.
.venv: pyproject.toml
	python3 -m venv .venv
	$(PYTHON) -m pip install --quiet -e '.[dev]'
	@touch .venv

# No prerequisite: made only if .env does not exist. Your keys are never replaced.
.env:
	cp .env.example .env
	chmod 600 .env
	@echo "Created .env from .env.example: fill in the keys."

# Blocks a commit that contains a secret (API key, Google secret).
.git/hooks/pre-commit:
	@command -v gitleaks >/dev/null || echo "Warning: install gitleaks, or commits will be refused."
	printf '#!/bin/sh\ncd "$$(git rev-parse --show-toplevel)" || exit 1\nexec gitleaks protect --staged --redact -v -c .gitleaks.toml\n' > $@
	chmod +x $@

test: ## Run the tests (fake clients: no API key, no cost)
	$(PYTHON) -m pytest -q

chat: ## Chat in the terminal
	$(PYTHON) -m assistant

web: ## Start the web page (phone, through Tailscale)
	$(PYTHON) -m assistant web

brief: ## Morning brief
	$(PYTHON) -m assistant brief

login: ## Connect Google (opens the browser)
	$(PYTHON) -m assistant login

backup: ## Write a backup of the data now
	$(PYTHON) -m assistant backup

backups: ## List the backups
	$(PYTHON) -m assistant backup list

restore: ## Put a backup back: make restore FILE=path/to/assistant-....tar.gz
	@test -n "$(FILE)" || { echo "Usage: make restore FILE=path/to/backup.tar.gz (see: make backups)"; exit 1; }
	$(PYTHON) -m assistant restore "$(FILE)"

update: ## Get the latest code, test it, restart the service if installed
	git pull
	$(PYTHON) -m pip install --quiet -e '.[dev]'
	$(PYTHON) -m pytest -q
	@if systemctl --user is-active --quiet assistant-web; then \
	  systemctl --user restart assistant-web && echo "assistant-web restarted"; fi

services: ## Server: web page always on + nightly backup (systemd)
	mkdir -p $(UNITS)
	cp deploy/assistant-web.service deploy/assistant-backup.service deploy/assistant-backup.timer $(UNITS)/
	systemctl --user daemon-reload
	systemctl --user enable --now assistant-web assistant-backup.timer
	loginctl enable-linger $(USER)
	@echo "Next: sudo tailscale serve --bg 8765 (once)"
