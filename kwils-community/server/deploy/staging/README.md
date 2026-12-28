# Kwils Staging

Staging is isolated from production by hostname, process, port, data directory,
database, media directory, JWT secret, and feature-flag namespace.

- Host: `staging-api.kwils.cn`
- Service: `kwils-api-staging`
- Port: `8788` (loopback through Nginx only)
- App directory: `/opt/kwils-staging/server`
- Environment: `/etc/kwils/staging.env`
- Data: `/var/lib/kwils-staging`
- TLS: Let's Encrypt certificate for `staging-api.kwils.cn`

Upload code without `.env`, `data`, `dist`, or `node_modules`, then run
`bash /opt/kwils-staging/server/deploy/staging/deploy-staging.sh`.

The checked-in Nginx configuration expects the certificate to exist. For a new
host, install the HTTP-only virtual host first, create the DNS record, and use
Certbot to provision the certificate before installing this final TLS config.

Production paths and the `kwils-api` service must not be modified by this flow.
