#!/usr/bin/env bash
# deploy.sh — upload the release tarball to the server, extract, and restart
# the changed services with a health check.
#
# Usage:
#   ./deploy/scripts/deploy.sh <user>@<server> [TARBALL]
#
# Requires: the tarball from build-release.sh, ssh + scp access.
set -euo pipefail

TARGET="${1:?usage: deploy.sh <user>@<server> [tarball]}"
TARBALL="${2:-deploy/dist/saportal-release.tar.gz}"
REMOTE_TARBALL="/tmp/saportal-release.tar.gz"

[ -f "$TARBALL" ] || { echo "Tarball not found: $TARBALL — run build-release.sh first"; exit 1; }

SERVICES="dataservice identity project tracking expense analytics notification timesheets leaves payroll ai operations admin-console"

echo "==> Uploading $TARBALL to $TARGET"
scp "$TARBALL" "$TARGET:$REMOTE_TARBALL"

echo "==> Extracting on server"
ssh "$TARGET" "sudo tar -xzf $REMOTE_TARBALL -C /opt/saportal && rm -f $REMOTE_TARBALL && sudo chown -R saportal:saportal /opt/saportal"

echo "==> Placing env files (from deploy/env — run generate-env.sh first)"
for svc in $SERVICES webui; do
  if [ -f "deploy/env/$svc.env" ]; then
    scp "deploy/env/$svc.env" "$TARGET:/tmp/$svc.env"
    ssh "$TARGET" "sudo cp /tmp/$svc.env /opt/saportal/$svc/.env && sudo chown saportal:saportal /opt/saportal/$svc/.env && rm /tmp/$svc.env"
  fi
done

echo "==> Restarting services"
ssh "$TARGET" "sudo systemctl restart saportal-webui saportal-admin-console"
for svc in $SERVICES; do
  ssh "$TARGET" "sudo systemctl enable --now saportal@$svc"
done

echo "==> Health checks (60s timeout)"
FAIL=0
for svc in $SERVICES; do
  case "$svc" in
    dataservice) port=8000;; identity) port=8001;; project) port=8002;;
    tracking) port=8003;; expense) port=8004;; analytics) port=8005;;
    notification) port=8006;; timesheets) port=8008;; leaves) port=8009;;
    payroll) port=8010;; ai) port=8011;; operations) port=8012;;
    admin-console) port=8020;;
  esac
  if ssh "$TARGET" "curl -fsS --max-time 60 http://localhost:$port/ >/dev/null 2>&1 || curl -fsS --max-time 60 http://localhost:$port/healthz >/dev/null 2>&1"; then
    echo "    OK   $svc (:$port)"
  else
    echo "    FAIL $svc (:$port) — check: ssh $TARGET 'sudo journalctl -u saportal@$svc -n 50 --no-pager'"
    FAIL=1
  fi
done

if [ "$FAIL" -eq 0 ]; then
  echo "==> All services healthy. Web UI should be live at https://<your-domain>"
else
  echo "==> Some services failed — see log commands above."
  exit 1
fi
