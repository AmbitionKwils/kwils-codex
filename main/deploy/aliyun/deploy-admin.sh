#!/usr/bin/env bash
set -euo pipefail

APP_DIR="${APP_DIR:-/var/www/kwils}"
ADMIN_DIR="$APP_DIR/apps/admin"
SERVICE_NAME="${SERVICE_NAME:-kwils-admin}"
ENV_FILE="${ENV_FILE:-/etc/kwils/admin.env}"

for key in ADMIN_JWT_SECRET ADMIN_LOGIN_EMAIL ADMIN_LOGIN_PASSWORD_HASH; do
  if ! sudo grep -Eq "^${key}=.+$" "$ENV_FILE"; then
    echo "Deployment blocked: missing ${key} in ${ENV_FILE}."
    exit 1
  fi
done

cd "$APP_DIR"

git fetch --all --prune
git pull --ff-only

cd "$ADMIN_DIR"
npm ci
npm run typecheck
npm run build

sudo mkdir -p "$APP_DIR/data"
sudo chown -R www-data:www-data "$APP_DIR/data"
sudo cp "$APP_DIR/deploy/aliyun/kwils-admin.service" /etc/systemd/system/kwils-admin.service
sudo systemctl daemon-reload

rm -rf .next/standalone/.next/static
cp -R .next/static .next/standalone/.next/static
if [ -d public ]; then
  rm -rf .next/standalone/public
  cp -R public .next/standalone/public
fi

sudo systemctl restart "$SERVICE_NAME"
sudo systemctl --no-pager --full status "$SERVICE_NAME"
