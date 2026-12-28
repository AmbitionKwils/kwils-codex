#!/usr/bin/env bash
set -euo pipefail

APP_DIR=/opt/kwils-staging/server
ENV_FILE=/etc/kwils/staging.env

cd "$APP_DIR"

if [ ! -f "$ENV_FILE" ]; then
  echo "ERROR: missing $ENV_FILE"
  exit 1
fi

npm ci
npm run build

install -d -m 755 /var/lib/kwils-staging
install -m 644 deploy/staging/kwils-api-staging.service /etc/systemd/system/kwils-api-staging.service
systemctl daemon-reload
systemctl enable kwils-api-staging
systemctl restart kwils-api-staging

sleep 2
curl --fail --silent --show-error http://127.0.0.1:8788/health >/dev/null
echo "staging deploy verified"
