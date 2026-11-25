#!/usr/bin/env bash
#
# One-time setup for the APP server (Amazon Linux 2023, t3.small). Run once, as ec2-user:
#
#   bash app-server.sh
#
# Installs Docker and the Compose plugin, adds swap, and creates /opt/weekly-report.
# Safe to run again: every step checks before it acts.
# See docs/DEPLOYMENT.md, step 5.

set -euo pipefail

echo "==> Swap (1 GB)"
# A t3.small has 2 GB. The backend is capped at 1 GB, but an image pull plus a JVM starting
# up can spike past what is left; swap turns that into a slow moment instead of the kernel
# killing a container.
if ! swapon --show | grep -q /swapfile; then
    sudo dd if=/dev/zero of=/swapfile bs=1M count=1024 status=none
    sudo chmod 600 /swapfile
    sudo mkswap /swapfile >/dev/null
    sudo swapon /swapfile
    echo '/swapfile swap swap defaults 0 0' | sudo tee -a /etc/fstab >/dev/null
fi

echo "==> Docker"
sudo dnf install -y docker
sudo systemctl enable --now docker
# Lets ec2-user (and so Jenkins, which signs in as ec2-user) run docker without sudo.
# Takes effect from the next login.
sudo usermod -aG docker ec2-user

echo "==> Docker Compose plugin"
# Amazon Linux's docker package does not include Compose, so install the official plugin.
if ! docker compose version >/dev/null 2>&1; then
    sudo mkdir -p /usr/local/lib/docker/cli-plugins
    sudo curl -fsSL \
        "https://github.com/docker/compose/releases/latest/download/docker-compose-linux-$(uname -m)" \
        -o /usr/local/lib/docker/cli-plugins/docker-compose
    sudo chmod +x /usr/local/lib/docker/cli-plugins/docker-compose
fi

echo "==> App directory"
sudo mkdir -p /opt/weekly-report
sudo chown ec2-user:ec2-user /opt/weekly-report
chmod 750 /opt/weekly-report

echo
echo "Done. Next:"
echo "  1. Log out and back in, so the docker group applies."
echo "  2. Create /opt/weekly-report/app.env from deploy/app.env.example, then: chmod 600 /opt/weekly-report/app.env"
echo "  3. Check the AWS CLI sees the instance role:  aws sts get-caller-identity"
