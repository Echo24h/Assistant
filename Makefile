# Common commands. `make` or `make help` lists them.
#
# Run it (Docker):  git clone ... && cd Assistant && make setup
# Develop (venv):   make install && make test

PYTHON := .venv/bin/python
# The data folder, read from its one line of .env (the keys are never loaded into make).
DATA   := $(patsubst ~%,$(HOME)%,$(or $(shell grep -s '^ASSISTANT_DATA_DIR=' .env | cut -d= -f2),~/.local/share/assistant))
# Files written by the containers belong to you (compose.yaml, user:).
export UID := $(shell id -u)
export GID := $(shell id -g)
# A one-off container with the app's image: no network, the data mounted.
RUN    := docker compose run --rm --no-deps backup

.PHONY: help server setup up down logs login chat brief bugs products backup backups restore update \
        install test dev

help: ## List the commands
	@grep -E '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  make %-10s %s\n", $$1, $$2}'

# --- Run it (Docker) ---

server: ## Prepare a fresh Debian/Ubuntu server, once (updates, Docker, Tailscale SSH)
	@sh deploy/server.sh

setup: ## Install everything in one command (BACKUP=file to restore one first)
	@BACKUP="$(BACKUP)" sh deploy/setup.sh

up: ## Build and start (Tailscale, page, nightly backup); again after a change
	docker compose up -d --build

down: ## Stop everything (the data and the Tailscale login stay)
	docker compose down

logs: ## Follow what the containers print (Ctrl+C to quit)
	docker compose logs -f --tail=50

login: ## Connect Google: open the printed link on THIS computer
	docker compose build -q app
	docker run --rm -it -p 127.0.0.1:8090:8090 --env-file .env -e ASSISTANT_DATA_DIR=/data \
	  -e ASSISTANT_LOGIN_PORT=8090 -v $(DATA):/data --user $(UID):$(GID) assistant login
	docker compose restart app

chat: ## Chat in the terminal (with the running page's data)
	docker compose exec app python -m assistant

brief: ## Morning brief: events, important email, tasks
	docker compose exec app python -m assistant brief

bugs: ## Bugs reported with 🐞 or in the chat (close one: make bugs ARGS="fix 3")
	$(RUN) bugs $(ARGS)

products: ## Product requests and products to fix (make products ARGS="done 3")
	$(RUN) products $(ARGS)

backup: ## Write a backup of the data now
	$(RUN) backup

backups: ## List the backups
	$(RUN) backup list

restore: ## Put a backup back: make restore FILE=path/to/assistant-....tar.gz
	@test -n "$(FILE)" || { echo "Usage: make restore FILE=path/to/backup.tar.gz (see: make backups)"; exit 1; }
	docker compose stop app backup
	docker compose run --rm --no-deps -v "$(abspath $(FILE))":/restore.tar.gz:ro backup restore /restore.tar.gz
	docker compose start app backup

update: ## Get the latest code and restart with it (data kept)
	git pull
	docker compose up -d --build

# --- Develop (venv on this computer) ---

install: .venv .env .git/hooks/pre-commit ## Python env, dependencies, .env, secret check
	@echo "Done. make test, then make dev (or make setup to run it with Docker)."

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

dev: ## The page on this computer only, as the owner (http://127.0.0.1:8765)
	ASSISTANT_WEB_DEV_USER=$$(grep '^ASSISTANT_WEB_USERS=' .env | cut -d= -f2 | cut -d= -f1) \
	  $(PYTHON) -m assistant web
