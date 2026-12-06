#!/usr/bin/env bash
# generate-env.sh — create production .env files for every service.
#
# Run ONCE (locally or on the server). Produces one .env per service in
# deploy/env/<service>.env with freshly generated secrets.
#
# Usage:
#   ./deploy/scripts/generate-env.sh [DATABASE_URL]
#
# Example:
#   ./deploy/scripts/generate-env.sh "postgres://saportal:CHANGE_ME@localhost:5432/saportal?sslmode=disable"
set -euo pipefail

cd "$(dirname "$0")/.."
ENV_DIR="env"
mkdir -p "$ENV_DIR"

DATABASE_URL="${1:-postgres://saportal:CHANGE_ME@localhost:5432/saportal?sslmode=disable}"

rand() { openssl rand -base64 48 | tr -d '\n' | tr '+/' '-_' ; }
rand32() { openssl rand -base64 32 | tr -d '\n' ; }

JWT_SECRET="$(rand)"
INTERNAL_TOKEN="$(rand)"
AI_ENCRYPTION_KEY="$(rand32)"
ADMIN_TOKEN="$(rand)"

# Shared env for all logic services (they read only what they need;
# extra vars are ignored).
write_logic_env() {
  local svc="$1" port="$2"
  cat > "$ENV_DIR/$svc.env" <<EOF
APP_ENV=production
HTTP_PORT=$port
DATASERVICE_URL=http://localhost:8000
INTERNAL_TOKEN=$INTERNAL_TOKEN
JWT_SECRET=$JWT_SECRET
EOF
  echo "  wrote $ENV_DIR/$svc.env"
}

echo "Generating production env files into $ENV_DIR/"

cat > "$ENV_DIR/dataservice.env" <<EOF
APP_ENV=production
HTTP_PORT=8000
DATABASE_URL=$DATABASE_URL
INTERNAL_TOKEN=$INTERNAL_TOKEN
TX_IDLE_TIMEOUT=60s
EOF
echo "  wrote $ENV_DIR/dataservice.env"

write_logic_env identity    8001
write_logic_env project     8002
write_logic_env tracking    8003
write_logic_env expense     8004
write_logic_env analytics   8005
write_logic_env notification 8006
write_logic_env timesheets  8008
write_logic_env leaves      8009
write_logic_env payroll     8010
write_logic_env ai          8011
write_logic_env operations  8012

cat > "$ENV_DIR/gateway.env" <<EOF
APP_ENV=production
HTTP_PORT=8080
IDENTITY_URL=http://localhost:8001
PROJECT_URL=http://localhost:8002
TRACKING_URL=http://localhost:8003
EXPENSE_URL=http://localhost:8004
ANALYTICS_URL=http://localhost:8005
NOTIFICATION_URL=http://localhost:8006
TIMESHEETS_URL=http://localhost:8008
LEAVES_URL=http://localhost:8009
PAYROLL_URL=http://localhost:8010
AI_URL=http://localhost:8011
OPERATIONS_URL=http://localhost:8012
INTERNAL_TOKEN=$INTERNAL_TOKEN
JWT_SECRET=$JWT_SECRET
CORS_ALLOWED_ORIGINS=https://saportal.sagroupz.com
EOF
echo "  wrote $ENV_DIR/gateway.env"

cat > "$ENV_DIR/admin-console.env" <<EOF
APP_ENV=production
HTTP_PORT=8020
CONSOLE_TOKEN=$ADMIN_TOKEN
CONSOLE_SUDO=sudo -n
EOF
echo "  wrote $ENV_DIR/admin-console.env"

cat > "$ENV_DIR/webui.env" <<EOF
# Built into the Next.js bundle at build time (NEXT_PUBLIC_API_URL).
# Runtime file kept for reference only.
NEXT_PUBLIC_API_URL=https://portal.example.com
PORT=3000
HOSTNAME=127.0.0.1
EOF
echo "  wrote $ENV_DIR/webui.env"

cat <<'EOF'

Done. IMPORTANT follow-ups:
  1. Review every file in deploy/env/ — set the real DATABASE_URL and domain.
  2. deploy/env/* is git-ignored; keep these files private (they contain secrets).
  3. The Gemini API key stored in the DB was sealed with the DEV encryption
     key. After deploy, re-enter it in Administration -> AI Settings so it is
     re-sealed with AI_ENCRYPTION_KEY above.
  4. admin-console token:  see deploy/env/admin-console.env (CONSOLE_TOKEN).
EOF
