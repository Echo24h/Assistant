#!/bin/sh
# One-command install with Docker: `make setup` (or `make setup BACKUP=file`).
# 1. checks Docker; 2. creates .env and asks what is missing (Claude key,
# your Tailscale login and name); 3. optionally restores a backup;
# 4. builds and starts everything; 5. shows the Tailscale login link (first
# time) and the address of the page. Safe to run again: it only asks what
# is still missing and never replaces a value already in .env.
set -e
cd "$(dirname "$0")/.."

if ! command -v docker >/dev/null || ! docker compose version >/dev/null 2>&1; then
  echo "Docker with Compose is needed: https://docs.docker.com/engine/install/"
  echo "(on Debian/Ubuntu/Raspberry Pi OS: curl -fsSL https://get.docker.com | sh)"
  exit 1
fi

# --- .env: secrets and settings, mode 600, never in the image or in git ---
if [ ! -f .env ]; then
  cp .env.example .env
  chmod 600 .env
  echo "Created .env from .env.example."
fi

value() { grep "^$1=" .env | head -1 | cut -d= -f2-; }
set_value() {  # replace the line KEY=... of .env (the value never contains "|")
  sed -i "s|^$1=.*|$1=$2|" .env
}

if [ -z "$(value ANTHROPIC_API_KEY)" ]; then
  echo "Claude API key (console.anthropic.com > API keys); it is not shown while typed:"
  stty -echo 2>/dev/null || true
  read -r key
  stty echo 2>/dev/null || true
  echo
  set_value ANTHROPIC_API_KEY "$key"
fi
if [ -z "$(value ASSISTANT_WEB_USERS)" ]; then
  printf "Your Tailscale login (the e-mail you sign in to Tailscale with): "
  read -r login
  printf "Your first name: "
  read -r name
  set_value ASSISTANT_WEB_USERS "$login=$name"   # you are the owner (first)
fi

# --- data folder: created by us (not by Docker, which would make it root's) ---
data="$(value ASSISTANT_DATA_DIR)"
data="${data:-$HOME/.local/share/assistant}"
case "$data" in "~"*) data="$HOME${data#\~}" ;; esac  # ~/... -> /home/you/...
mkdir -p "$data"
chmod 700 "$data"

if [ -n "$BACKUP" ]; then
  echo "Restoring $BACKUP into $data ..."
  docker compose build -q app
  echo y | docker run --rm -i --env-file .env -e ASSISTANT_DATA_DIR=/data \
    -v "$data":/data -v "$(realpath "$BACKUP")":/restore.tar.gz:ro \
    --user "$(id -u):$(id -g)" --network none assistant restore /restore.tar.gz
fi

# --- start ---
env UID="$(id -u)" GID="$(id -g)" docker compose up -d --build  # bash: UID is read-only, env works

echo "Waiting for Tailscale..."
i=0
while [ $i -lt 30 ]; do
  link="$(docker compose logs tailscale 2>/dev/null | grep -o 'https://login.tailscale.com/[^ ]*' | tail -1)"
  address="$(docker compose exec -T tailscale tailscale serve status 2>/dev/null | grep -o 'https://[^ ]*' | head -1)"
  [ -n "$address" ] && break
  if [ -n "$link" ]; then
    echo "First time: open this link to add the machine \"assistant\" to your tailnet:"
    echo "  $link"
    echo "(waiting until it is done...)"
    while [ -z "$address" ]; do
      sleep 3
      address="$(docker compose exec -T tailscale tailscale serve status 2>/dev/null | grep -o 'https://[^ ]*' | head -1)"
    done
    break
  fi
  i=$((i + 1))
  sleep 2
done

if [ -n "$address" ]; then
  echo "Ready: open $address on your phone (Tailscale on), then Add to Home Screen."
else
  echo "Started, but Tailscale is not ready yet: see make logs."
fi
echo "Optional, calendar and Gmail: docs/INSTALL.md section 3, then make login."
