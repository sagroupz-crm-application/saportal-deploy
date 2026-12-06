#!/usr/bin/env bash
# Retry creating the 7 repos blocked by GitHub's secondary rate limit, then
# push the remaining code repos. Designed to be patient: waits first, and
# spaces every API call.
set -uo pipefail

ROOT="D:/sa/SA PORTAL"
TOKEN="$(cat ~/.saportal-gh-token)"
AUTH="Authorization: Bearer $TOKEN"
MISSING="saportal-ai saportal-operations saportal-gateway saportal-admin-console saportal-webui saportal-mobile saportal-deploy"

echo "Waiting 600s for the rate-limit block to clear..."
sleep 600

create() {
  local name="$1"
  for attempt in 1 2 3 4; do
    local code
    code=$(curl -s -o /tmp/rb.json -w "%{http_code}" -X POST -H "$AUTH" \
      -H "Accept: application/vnd.github+json" https://api.github.com/user/repos \
      -d "{\"name\":\"$name\",\"private\":true,\"description\":\"SA Portal - $name microservice\"}")
    if [ "$code" = "201" ]; then echo "created $name"; return 0; fi
    if grep -q 'already exists' /tmp/rb.json 2>/dev/null; then echo "exists $name"; return 0; fi
    echo "retry $attempt for $name (http $code) — backing off 300s"
    sleep 300
  done
  echo "GIVEUP $name"; return 1
}

for r in $MISSING; do create "$r"; sleep 30; done

push() {  # dir repo
  cd "$ROOT/$1"
  if git push "https://designsagokul:${TOKEN}@github.com/designsagokul/$2.git" main:main 2>&1 | sed "s/${TOKEN}/***/g" | tail -1; then
    echo "pushed $2"
  else echo "PUSH FAILED $2"; fi
}

push ai saportal-ai
push operations saportal-operations
push gateway saportal-gateway
push admin-console saportal-admin-console
push frontend-service saportal-webui
push deploy saportal-deploy
echo "RETRY DONE"
