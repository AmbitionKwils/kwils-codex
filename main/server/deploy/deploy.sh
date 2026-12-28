#!/usr/bin/env bash
# Build & (re)start the API. Run as root on the ECS, after code is uploaded to
# /opt/kwils/server and /opt/kwils/server/.env exists.
#   bash /opt/kwils/server/deploy/deploy.sh
set -euo pipefail

cd /opt/kwils/server

if [ ! -f .env ]; then
  echo "ERROR: /opt/kwils/server/.env missing. Copy deploy/.env.production.example to .env and fill it."
  exit 1
fi

npm ci
npm run build

# Install/refresh the systemd unit, then restart.
install -m 644 deploy/kwils-api.service /etc/systemd/system/kwils-api.service
systemctl daemon-reload
systemctl enable kwils-api
systemctl restart kwils-api

sleep 2
echo "---- health ----"
curl -s http://127.0.0.1:8787/health || echo "(no response — check: journalctl -u kwils-api -n 50)"
echo
echo "deploy done."
