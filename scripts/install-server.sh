#!/usr/bin/env bash
# install-server.sh — one-time server preparation on the Contabo Ubuntu box.
# Run as root (or with sudo). Idempotent: safe to re-run.
#
# What it does:
#   1. Creates the `saportal` service user and /opt/saportal layout
#   2. Installs systemd units + sudoers file, reloads systemd
#   3. Configures UFW (22/80/443)
#   4. Installs Caddy from the official apt repo
#   5. Creates the Postgres DB/user and applies all migrations
#
# Usage:  sudo ./install-server.sh [DB_PASSWORD]
set -euo pipefail

DEPLOY_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DB_PASSWORD="${1:-}"
DB_NAME="saportal"
DB_USER="saportal"

echo "==> [1/5] saportal user + /opt layout"
if ! id saportal >/dev/null 2>&1; then
  useradd --system --home /opt/saportal --shell /usr/sbin/nologin saportal
fi
mkdir -p /opt/saportal
chown saportal:saportal /opt/saportal

echo "==> [2/5] systemd units + sudoers"
install -m 0644 "$DEPLOY_DIR/systemd/saportal@.service" /etc/systemd/system/saportal@.service
install -m 0644 "$DEPLOY_DIR/systemd/saportal-webui.service" /etc/systemd/system/saportal-webui.service
install -m 0644 "$DEPLOY_DIR/systemd/saportal-admin-console.service" /etc/systemd/system/saportal-admin-console.service
install -m 0440 "$DEPLOY_DIR/sudoers/saportal-console" /etc/sudoers.d/saportal-console
systemctl daemon-reload

echo "==> [3/5] firewall"
if command -v ufw >/dev/null 2>&1; then
  ufw allow 22/tcp  || true
  ufw allow 80/tcp  || true
  ufw allow 443/tcp || true
  ufw --force enable || true
fi

echo "==> [4/5] Caddy"
if ! command -v caddy >/dev/null 2>&1; then
  apt-get update
  apt-get install -y debian-keyring debian-archive-keyring apt-transport-https curl
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' \
    | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' \
    > /etc/apt/sources.list.d/caddy-stable.list
  apt-get update
  apt-get install -y caddy
fi
echo "    Edit /etc/caddy/Caddyfile (copy from $DEPLOY_DIR/caddy/Caddyfile,"
echo "    set your domain), then: systemctl reload caddy"

echo "==> [5/5] Postgres database + migrations"
if [ -z "$DB_PASSWORD" ]; then
  echo "    Skipped (no DB password given). Re-run: sudo $0 <db_password>"
else
  sudo -u postgres psql -v ON_ERROR_STOP=1 <<SQL
CREATE USER $DB_USER WITH PASSWORD '$DB_PASSWORD';
CREATE DATABASE $DB_NAME OWNER $DB_USER;
SQL
  MIG_DIR="$DEPLOY_DIR/../dataservice/migrations"
  for f in $(ls "$MIG_DIR"/*.sql | sort); do
    echo "    applying $(basename "$f")"
    sudo -u postgres psql -d "$DB_NAME" -v ON_ERROR_STOP=1 -f "$f"
  done
  # Full privileges for the app role. Migrations run as the postgres
  # superuser, so without this the app role owns nothing. BYPASSRLS keeps
  # production behavior identical to dev (where the app connects as a
  # superuser and org scoping is applied by the services, not the DB).
  sudo -u postgres psql -d "$DB_NAME" -v ON_ERROR_STOP=1 <<'SQL'
GRANT ALL PRIVILEGES ON DATABASE saportal TO saportal;
GRANT ALL ON SCHEMA public TO saportal;
GRANT ALL ON ALL TABLES IN SCHEMA public TO saportal;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO saportal;
GRANT ALL ON ALL FUNCTIONS IN SCHEMA public TO saportal;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO saportal;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON SEQUENCES TO saportal;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON FUNCTIONS TO saportal;
ALTER ROLE saportal BYPASSRLS;
SQL
  echo "    Migrations complete. Update deploy/env/dataservice.env DATABASE_URL:"
  echo "    postgres://$DB_USER:$DB_PASSWORD@localhost:5432/$DB_NAME?sslmode=disable"
fi

echo "==> Done. Next: copy env files to /opt/saportal/<svc>/.env and enable units:"
echo "    systemctl enable --now saportal@dataservice ... (or use the admin-console)"
