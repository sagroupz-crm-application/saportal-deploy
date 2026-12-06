#!/usr/bin/env bash
# build-release.sh — cross-compile every Go service for Linux and build the
# Next.js frontend, then pack one release tarball.
#
# Run locally (git-bash on Windows works; Go toolchain + Node required).
#
# Usage:
#   ./deploy/scripts/build-release.sh [DOMAIN]
#   DOMAIN defaults to https://portal.example.com
set -euo pipefail

cd "$(dirname "$0")/../.."
ROOT="$(pwd)"
DOMAIN="${1:-https://portal.example.com}"
DIST="deploy/dist"
mkdir -p "$DIST"

export PATH="/c/Program Files/Go/bin:$PATH"

GO_SERVICES="gateway dataservice identity project tracking expense analytics notification timesheets leaves payroll ai operations admin-console"

echo "==> [1/3] Cross-compiling Go services (linux/amd64)"
for svc in $GO_SERVICES; do
  out="bin/$svc-linux"
  [ "$svc" = "ai" ] && out="bin/ai-release-linux"
  echo "    building $svc -> $svc/$out"
  (cd "$svc" && GOOS=linux GOARCH=amd64 go build -o "$out" .)
done

echo "==> [2/3] Building web UI"
(cd frontend-service && { [ -d node_modules ] || npm ci; } && NEXT_PUBLIC_API_URL="$DOMAIN" npm run build)

echo "==> [3/3] Packing release tarball"
rm -rf "$DIST/release"
mkdir -p "$DIST/release"
for svc in $GO_SERVICES; do
  bin="bin/$svc-linux"
  [ "$svc" = "ai" ] && bin="bin/ai-release-linux"
  mkdir -p "$DIST/release/$svc/bin"
  cp "$svc/$bin" "$DIST/release/$svc/bin/$svc"
done
mkdir -p "$DIST/release/frontend-service"
cp -r frontend-service/.next/standalone/. "$DIST/release/frontend-service/" 2>/dev/null || true
cp -r frontend-service/.next/static "$DIST/release/frontend-service/.next/static" 2>/dev/null || true
cp -r frontend-service/public "$DIST/release/frontend-service/public" 2>/dev/null || true
# env templates (secrets NOT included — copied on server from deploy/env/)
mkdir -p "$DIST/release/env"
for svc in $GO_SERVICES webui; do
  [ -f "deploy/env/$svc.env" ] && cp "deploy/env/$svc.env" "$DIST/release/env/"
done

MANIFEST="$DIST/release/MANIFEST.txt"
{
  echo "SA Portal release — built $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "domain: $DOMAIN"
  echo "services:"
  for svc in $GO_SERVICES; do echo "  - $svc"; done
  echo "  - webui"
} > "$MANIFEST"

TARBALL="$DIST/saportal-release.tar.gz"
tar -czf "$TARBALL" -C "$DIST/release" .
echo "==> Done: $TARBALL"
echo "    Upload with: ./deploy/scripts/deploy.sh <server_user>@<server_ip>"
