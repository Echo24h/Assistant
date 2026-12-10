#!/bin/sh
# Prepare a fresh Debian/Ubuntu machine as a home server, once: `make server`
# (docs/INSTALL.md, section "Home server"). Then `make setup` starts the
# assistant.
#
# 1. automatic security updates;
# 2. a 1 GB swap file if the machine has little memory (building the image
#    could run out of it);
# 3. never sleep; on a laptop, also keep running with the lid closed and stop
#    charging the battery at 80% (always plugged in, a full battery wears out);
# 4. Docker (its official installer) and your user in the docker group;
# 5. Tailscale on the host, with Tailscale SSH: you reach the server from your
#    own devices only.
# Safe to run again: each step is skipped when already done.
set -e

if ! command -v apt-get >/dev/null; then
  echo "This script is for Debian or Ubuntu (apt)."; exit 1
fi

echo "1/5 Automatic security updates"
sudo apt-get update -q
sudo apt-get install -y -q unattended-upgrades git make curl ca-certificates
printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\n' \
  | sudo tee /etc/apt/apt.conf.d/20auto-upgrades >/dev/null

echo "2/5 Swap (only with less than 2 GB of memory)"
memory_kb=$(awk '/MemTotal/ {print $2}' /proc/meminfo)
if [ "$memory_kb" -lt 2000000 ] && [ ! -f /swapfile ]; then
  sudo fallocate -l 1G /swapfile
  sudo chmod 600 /swapfile
  sudo mkswap /swapfile >/dev/null
  sudo swapon /swapfile
  echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab >/dev/null
fi

echo "3/5 Never sleep (and, on a laptop: lid closed, battery limit)"
sudo systemctl mask --quiet sleep.target suspend.target hibernate.target hybrid-sleep.target
limit=/sys/class/power_supply/BAT0/charge_control_end_threshold
if [ -e /sys/class/power_supply/BAT0 ]; then
  sudo mkdir -p /etc/systemd/logind.conf.d
  printf '[Login]\nHandleLidSwitch=ignore\nHandleLidSwitchExternalPower=ignore\n' \
    | sudo tee /etc/systemd/logind.conf.d/lid.conf >/dev/null
  if [ -e "$limit" ]; then
    # Written again at each start by a small systemd service.
    printf '[Unit]\nDescription=Stop charging the battery at 80 percent\n\n[Service]\nType=oneshot\nExecStart=/bin/sh -c "echo 80 > %s"\n\n[Install]\nWantedBy=multi-user.target\n' "$limit" \
      | sudo tee /etc/systemd/system/battery-limit.service >/dev/null
    sudo systemctl enable --now --quiet battery-limit.service
  else
    echo "   (this laptop has no charge limit setting: skipped)"
  fi
fi

echo "4/5 Docker"
if ! command -v docker >/dev/null; then
  # Docker's official installer: a script from get.docker.com, run as root.
  curl -fsSL https://get.docker.com | sudo sh
fi
sudo groupadd -f docker           # made by the installer; -f: no error if it exists
sudo usermod -aG docker "$USER"   # docker without sudo (after a new login)

echo "5/5 Tailscale on the host, with SSH"
if ! command -v tailscale >/dev/null; then
  # Tailscale's official installer (it adds their apt repository).
  curl -fsSL https://tailscale.com/install.sh | sudo sh
fi
# Prints a link to open the first time. The host is "assistant-server";
# the page keeps its own machine "assistant" (the container of compose.yaml).
sudo tailscale up --ssh --hostname assistant-server

echo
echo "Done. Now:"
echo "  1. restart once (lid setting), then from your PC, through Tailscale:"
echo "       ssh $USER@assistant-server"
echo "  2. cd Assistant && make setup   (or with BACKUP=..., to bring your data)"
