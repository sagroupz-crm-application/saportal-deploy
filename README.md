# SA Portal — Production Deploy (Contabo / Ubuntu)

This folder contains everything needed to host SA Portal on a single Ubuntu
server (Contabo). Every service stays **individually hostable and
controllable** — each has its own systemd unit, its own directory under
`/opt/saportal/<name>`, and its own `.env`.

## Architecture on the server

```
Internet :443 ──► Caddy ──► /api/*  ──► gateway :8080 ──► 12 logic services :8001-8012
                      └──► /        ──► Next.js web UI (node) :3000  (127.0.0.1 only)

dataservice :8000 ──► Postgres (already deployed on the box)
admin-console :8020 ──► systemd control via sudoers-limited `systemctl`
                        (NOT public — SSH tunnel only)
```

One systemd template unit drives all Go services: `saportal@.service`, so
`systemctl restart saportal@gateway` restarts only the gateway. The
admin-console (`:8020`) wraps the same commands with a web UI: start /
stop / restart / pull-and-deploy / live logs (SSE).

## Prerequisites on the server

- Ubuntu 22.04/24.04, root SSH access
- Postgres already running (local or reachable on LAN) — DB, user, and
  migrations are created by `install-server.sh`
- Node 20+ (`curl -fsSL https://deb.nodesource.com/setup_20.x | bash -`)
- Go only needed if you build *on* the server — the default flow
  cross-compiles locally, so the server only needs Node + Caddy + Postgres

## Step-by-step (first deploy)

1. **Server prep** (run on the server, as root):
   ```bash
   sudo ./deploy/scripts/install-server.sh "<db_password>"
   ```
   Creates the `saportal` user, `/opt/saportal` layout, systemd units,
   sudoers, UFW rules, installs Caddy, creates the `saportal` DB/user and
   applies all 68 migrations from `dataservice/migrations/`.

2. **Generate production secrets** (locally):
   ```bash
   ./deploy/scripts/generate-env.sh "postgres://saportal:<db_password>@localhost:5432/saportal?sslmode=disable"
   ```
   Produces `deploy/env/<service>.env` for all 14 services with random
   JWT secret, internal token, AI encryption key, and admin-console token.
   **Review them** — especially `dataservice.env` (DATABASE_URL) and
   `webui.env` (your real domain).

3. **Build the release** (locally, needs Go + Node):
   ```bash
   ./deploy/scripts/build-release.sh "https://your-domain.com"
   ```
   Cross-compiles all 13 Go services for linux/amd64, builds the Next.js
   frontend with `NEXT_PUBLIC_API_URL` baked in, packs
   `deploy/dist/saportal-release.tar.gz`.

4. **Upload + start**:
   ```bash
   ./deploy/scripts/deploy.sh root@<server-ip>
   ```
   Extracts to `/opt/saportal`, places `.env` files, enables + starts all
   units, then health-checks every port.

5. **TLS + domain** — edit `/etc/caddy/Caddyfile` on the server (copy from
   `deploy/caddy/Caddyfile`, replace `portal.example.com`), then:
   ```bash
   sudo systemctl reload caddy
   ```
   Caddy obtains and renews the Let's Encrypt certificate automatically.

6. **Re-enter the Gemini API key** — the key stored in the DB was sealed
   with the dev encryption key. Go to Administration → AI Settings after
   first login and save it again so it is sealed with the production
   `AI_ENCRYPTION_KEY`.

7. **Admin console** (monitor / logs / redeploy):
   ```bash
   ssh -L 8020:localhost:8020 root@<server-ip>
   # open http://localhost:8020  (token in deploy/env/admin-console.env)
   ```

## Day-2 operations

| Task | Command |
|---|---|
| Restart one service | `systemctl restart saportal@gateway` |
| Logs (live) | `journalctl -u saportal@gateway -f` |
| Full redeploy after code changes | `./deploy/scripts/build-release.sh && ./deploy/scripts/deploy.sh root@<ip>` |
| Update one service from git | admin-console → Deploy (git pull → build → restart → health check) |
| DB backup (add as daily cron) | `pg_dump -U saportal saportal \| gzip > /backups/saportal-$(date +%F).sql.gz` |
| Caddy reload after domain change | `systemctl reload caddy` |

## Open decisions to fill in before going live

- [ ] Replace `portal.example.com` everywhere (Caddyfile, `webui.env`, build arg)
- [ ] Confirm prod `DATABASE_URL` matches step 1's password
- [ ] If the mobile app calls the API directly, set gateway CORS allowed
      origins accordingly
- [ ] Fill in each service's git repo URL in the admin-console settings
      (they live as individual repos you push to from local)
- [ ] Decide git host (GitHub per-service repos is the assumed default)

## Layout

```
deploy/
├── systemd/            units (template + webui + admin-console)
├── sudoers/            limited systemctl sudo for admin-console
├── caddy/              reverse proxy + TLS
├── scripts/
│   ├── generate-env.sh     one-time secret/env generation
│   ├── build-release.sh    local cross-compile + frontend build + tarball
│   ├── install-server.sh   one-time server prep (root)
│   └── deploy.sh           upload, extract, env, restart, health-check
├── env/                generated .env files (git-ignored, contains secrets)
└── README.md           this file
```
