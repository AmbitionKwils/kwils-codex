#!/usr/bin/env bash
# One-time server provisioning. Run as root on a fresh Ubuntu/Debian Aliyun ECS.
#   bash provision.sh
# (CentOS/Alibaba Cloud Linux users: replace apt-get with dnf/yum equivalents.)
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y curl ca-certificates gnupg ffmpeg nginx rsync

# Node.js 22 (required for built-in node:sqlite)
curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
apt-get install -y nodejs

# HTTPS via Let's Encrypt
apt-get install -y certbot python3-certbot-nginx

# App + data directories
mkdir -p /opt/kwils/server /var/lib/kwils

echo "----"
node -v
ffmpeg -version | head -1
echo "provision done. Next: upload code, create .env, run deploy.sh"
