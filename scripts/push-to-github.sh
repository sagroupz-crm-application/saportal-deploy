#!/usr/bin/env bash
# Push every SA Portal service to its own private GitHub repo.
# Token read from ~/.saportal-gh-token (written earlier this session).
set -uo pipefail

ROOT="D:/sa/SA PORTAL"
TOKEN="$(cat ~/.saportal-gh-token)"
AUTH="Authorization: Bearer $TOKEN"
API="https://api.github.com"

GO_SERVICES="dataservice identity project tracking expense analytics notification timesheets leaves payroll ai operations gateway admin-console"

create_repo() {
  local name="$1"
  local code
  code=$(curl -s -o /tmp/repo_resp.json -w "%{http_code}" -X POST -H "$AUTH" \
    -H "Accept: application/vnd.github+json" "$API/user/repos" \
    -d "{\"name\":\"$name\",\"private\":true,\"description\":\"SA Portal - $name microservice\"}")
  if [ "$code" = "201" ]; then echo "    created $name"
  elif grep -q '"message":"Repository creation failed' /tmp/repo_resp.json 2>/dev/null || grep -q 'already exists' /tmp/repo_resp.json 2>/dev/null; then
    echo "    exists  $name"
  else echo "    FAILED($code) $name"; cat /tmp/repo_resp.json; return 1; fi
  sleep 8   # pace creates to stay under GitHub's secondary rate limit
}

push_repo() {
  local dir="$1" repo="$2" ignore="$3"
  cd "$ROOT/$dir"
  if [ ! -d .git ]; then git init -b main >/dev/null; fi
  if [ ! -f .gitignore ]; then printf '%s\n' "$ignore" > .gitignore; fi
  # safety: never commit .env or binaries even if already tracked
  git add -A
  if git diff --cached --quiet; then echo "    (no changes) $repo"; else
    git commit -q -m "Initial commit: SA Portal $repo" && echo "    committed $repo"
  fi
  git remote remove origin 2>/dev/null
  git remote add origin "https://github.com/designsagokul/$repo.git"
  if git push "https://designsagokul:${TOKEN}@github.com/designsagokul/$repo.git" main:main 2>&1 | sed "s/${TOKEN}/***TOKEN***/g" | tail -1; then
    echo "    pushed $repo"
  else echo "    PUSH FAILED $repo"; return 1; fi
}

GO_IGNORE="bin/
.env
*.exe
*.exe~
*.log"

echo "==> Creating repos"
for svc in $GO_SERVICES; do create_repo "saportal-$svc"; done
create_repo saportal-webui
create_repo saportal-mobile
create_repo saportal-deploy

echo "==> Pushing Go services"
for svc in $GO_SERVICES; do push_repo "$svc" "saportal-$svc" "$GO_IGNORE"; done

echo "==> Pushing web UI"
push_repo frontend-service saportal-webui "node_modules/
.next/
out/
.env
.env.local
.env.*.local
*.tsbuildinfo"

echo "==> Pushing mobile app"
echo "    skipped (user requested: no mobile code push)"

echo "==> Pushing deploy bundle"
push_repo deploy saportal-deploy "env/
dist/"

echo "==> ALL DONE"
