#!/usr/bin/env bash
#
# One-time setup for the JENKINS server (Amazon Linux 2023, t3.small). Run once, as ec2-user:
#
#   bash jenkins-server.sh
#
# Installs Java 21, Jenkins LTS, Git and Docker, and adds swap. Safe to run again.
# See docs/DEPLOYMENT.md, step 7.
#
# Jenkins is installed directly on the server, not as a container. The pipeline mounts
# workspace paths into the containers it starts (ci/backend-tests.sh), and those paths only
# mean the same thing to Docker when Jenkins sees the same filesystem the Docker daemon does.

set -euo pipefail

echo "==> Swap (2 GB)"
# 2 GB of RAM has to hold Jenkins itself, a Maven build and a MySQL test container at once.
# Without swap the kernel kills one of them part-way through a build.
if ! swapon --show | grep -q /swapfile; then
    sudo dd if=/dev/zero of=/swapfile bs=1M count=2048 status=none
    sudo chmod 600 /swapfile
    sudo mkswap /swapfile >/dev/null
    sudo swapon /swapfile
    echo '/swapfile swap swap defaults 0 0' | sudo tee -a /etc/fstab >/dev/null
fi

echo "==> Java 21, Git, Docker"
# Jenkins requires Java 21 or later. Corretto is Amazon's OpenJDK build.
sudo dnf install -y java-21-amazon-corretto-headless fontconfig git docker
sudo systemctl enable --now docker

echo "==> Jenkins LTS"
# The repository file also tells dnf where to fetch the signing key. The commands follow
# https://www.jenkins.io/doc/book/installing/linux/ - if this download fails, take the
# current ones from that page.
if ! rpm -q jenkins >/dev/null 2>&1; then
    sudo curl -fsSL -o /etc/yum.repos.d/jenkins.repo https://pkg.jenkins.io/rpm-stable/jenkins.repo
    sudo dnf install -y jenkins
fi

# Lets the jenkins user run docker. It is effectively root on this machine - which is why
# this is a dedicated build server, reachable only from your IP.
sudo usermod -aG docker jenkins

sudo systemctl daemon-reload
sudo systemctl enable jenkins
# Restarted rather than started, so a re-run picks up the docker group.
sudo systemctl restart jenkins

echo
echo "Done. Jenkins is on port 8080. Initial admin password:"
sudo cat /var/lib/jenkins/secrets/initialAdminPassword 2>/dev/null \
    || echo "  (not created yet - wait a few seconds and run: sudo cat /var/lib/jenkins/secrets/initialAdminPassword)"
echo
echo "Check the instance role works for the jenkins user:"
echo "  sudo -u jenkins aws sts get-caller-identity"
