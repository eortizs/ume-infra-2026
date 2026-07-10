# ume-infra

Operational infra for the **UME ecosystem** stack exposed behind
`https://ume.people-ia.com`. Owned by / intended to be deployed to VPS that
already serves the `people-ia.com` SaaS tenant router (which lives in
`/etc/nginx/sites-available/people-ia.com` and runs `next dev` on `:1802`).

## Contents

```
.
├── README.md
├── CHANGELOG.md
├── systemd/
│   ├── ume-manage.service       # /home/UME/ume-management-core  :3002
│   ├── ume-explorer.service      # /home/UME/ume-explorer-ui      :3003
│   ├── ume-agent.service        # /home/UME/ume-management-agent  :3004
│   └── ume-ingest.service       # /home/UME/ume-ingest           :3001
├── nginx/
│   └── ume.people-ia.com        # Reverse proxy site (sites-available)
├── env/
│   ├── ume-manage.env.template
│   ├── ume-explorer.env.template
│   ├── ume-agent.env.template
│   └── ume-ingest.env.template
├── scripts/
│   ├── bootstrap-ume-stack.sh   # Idempotent install + enable + smoke
│   └── seed-demo-tenant.sh      # Inserts a demo tenant into ume-pg
├── docs/
│   ├── ARCHITECTURE.md
│   └── SECURITY.md
└── tests/
    └── smoke.sh                 # Curl-based end-to-end smoke
```

## Stack

| Component | Port | Public path | Reverse proxy location |
|-----------|------|-------------|------------------------|
| `ume-ingest` | 3001 | `/ingest` | `nginx/ume.people-ia.com` `location /ingest/` |
| `ume-management-core` | 3002 | `/manage` | `location /manage/` |
| `ume-explorer-ui` | 3003 | `/explore` | `location ^~ /explore` |
| `ume-management-agent` | 3004 | `/agent` | `location = /agent/api/v1/chat` (rate-limited) + `location /agent/` |
| `ume-pg` | 54329 | (loopback) | n/a; managed via `docker-compose` |

## Deployment

```bash
# 1. Edit env templates and fill real OPENROUTER_API_KEY
cp env/*.template /tmp
$EDITOR /tmp/ume-*.env
sudo cp /tmp/ume-*.env /etc/ume/
sudo chown ume-{manage,explorer,agent,ingest} /etc/ume/*

# 2. Run bootstrap
sudo bash scripts/bootstrap-ume-stack.sh

# 3. Seed demo data (optional)
sudo bash scripts/seed-demo-tenant.sh

# 4. Smoke
sudo bash tests/smoke.sh
```

## Security baseline

- Every service runs as its own `--system` user (no shell, no home).
- Env files are 0640 with per-service ownership.
- systemd hardening: `NoNewPrivileges`, `ProtectSystem=strict`, `ProtectHome=read-only`, `PrivateTmp`, kernel/runtime restrictions.
- nginx adds HSTS, X-Content-Type-Options, X-Frame-Options, Referrer-Policy, Permissions-Policy on every UME response.
- `X-Powered-By` is stripped.
- `/agent/api/v1/chat` is rate-limited (`limit_req zone=ume_chat:10m rate=10r/m`).

## Why this lives separately from people-ia SaaS

`*.people-ia.com` is a wildcard in `/etc/nginx/sites-available/people-ia.com`
that proxies to Next.js dev at `:1802` (`/opt/people-ia-saas/apps/panel`).
The middleware there redirects any unknown subdomain to `/t/<tenant>/login`,
which would have captured `ume.people-ia.com` (it's a valid slug) and broken
UME. We split this config into its own nginx site with `server_name
ume.people-ia.com` (exact match, so it preempts the wildcard).

