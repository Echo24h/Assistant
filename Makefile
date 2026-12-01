# Common commands. `make` or `make help` lists them.
# After `git clone ... && cd Assistant`: `make install`, fill in .env, `make test`.

PYTHON := .venv/bin/python
UNITS  := $(HOME)/.config/systemd/user
# The web port, read from that ONE line of .env (the keys are not loaded into make).
PORT   := $(or $(shell grep -s '^ASSISTANT_WEB_PORT=' .env | cut -d= -f2),8765)

.PHONY: help install test chat web tailscale brief login bugs products backup backups \
        restore update services start stop logs

help: ## List the commands
	@grep -E '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  make %-10s %s\n", $$1, $$2}'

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

web: tailscale ## Start the web page, published on your tailnet (phone)
	$(PYTHON) -m assistant web

# Publish 127.0.0.1:PORT on the tailnet, only if not done yet (sudo only then).
# Refuses Funnel: the page must never be on the internet.
tailscale: ## Publish the page on your tailnet only (done by make web and make services)
	@if ! command -v tailscale >/dev/null; then \
	  echo "Tailscale is not installed: the page stays local (http://127.0.0.1:$(PORT))."; \
	elif tailscale serve status 2>/dev/null | grep -qi "funnel on"; then \
	  echo "STOP: Tailscale Funnel is on, the page would be on the internet."; \
	  echo "Turn it off: sudo tailscale funnel reset"; exit 1; \
	elif tailscale serve status 2>/dev/null | grep -q "127.0.0.1:$(PORT)"; then \
	  echo "Tailscale already publishes the page (tailnet only)."; \
	else \
	  sudo tailscale serve --bg $(PORT); \
	fi

brief: ## Morning brief
	$(PYTHON) -m assistant brief

login: ## Connect Google (opens the browser)
	$(PYTHON) -m assistant login

bugs: ## Bugs reported with 🐞 or in the chat (close one: python -m assistant bugs fix 3)
	$(PYTHON) -m assistant bugs

products: ## Product requests, and products to fix (python -m assistant products done 3)
	$(PYTHON) -m assistant products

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

start: ## Server: start the web page service
	systemctl --user start assistant-web

stop: ## Server: stop the web page service (before make restore)
	systemctl --user stop assistant-web

logs: ## Server: follow the web page logs (Ctrl+C to quit)
	journalctl --user -u assistant-web -f

services: tailscale ## Server: web page always on + nightly backup (systemd)
	mkdir -p $(UNITS)
	cp deploy/assistant-web.service deploy/assistant-backup.service deploy/assistant-backup.timer $(UNITS)/
	systemctl --user daemon-reload
	systemctl --user enable --now assistant-web assistant-backup.timer
	loginctl enable-linger $(USER)
