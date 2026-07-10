# ume.people-ia.com — ecosystem UME (ingest / manage / explore / agent)
#
# Loaded as a separate nginx site so its lifecycle, headers and rate-limits
# stay independent of people-ia SaaS tenants. Owned by /opt/ume-stack (TBD repo).
#
# All identity headers are forwarded for manage/explore/agent; ingest stays
# unauthenticated (it's a first-write path already gated upstream by tenant
# knowledge of the entity model).

# ── Upstreams (loopback, systemd-managed) ────────────────────────────────────
upstream ume_ingest   { server 127.0.0.1:3001; keepalive 16; }
upstream ume_manage   { server 127.0.0.1:3002; keepalive 16; }
upstream ume_explorer { server 127.0.0.1:3003; keepalive 16; }
upstream ume_agent    { server 127.0.0.1:3004; keepalive 16; }

# ── Rate-limit zone for the chat endpoint ───────────────────────────────────
# Tuned for interactive chat (small burst, sustained low cap).
limit_req_zone $binary_remote_addr zone=ume_chat:10m rate=10r/m;
limit_req_status 429;

# ── HTTP → HTTPS + ACME ─────────────────────────────────────────────────────
server {
    listen 80;
    listen [::]:80;
    server_name ume.people-ia.com;

    location /.well-known/acme-challenge/ {
        root /var/www/letsencrypt;
    }

    location / {
        return 301 https://$host$request_uri;
    }
}

# ── HTTPS reverse proxy ─────────────────────────────────────────────────────
server {
    listen 443 ssl http2;
    listen [::]:443 ssl http2;
    server_name ume.people-ia.com;

    ssl_certificate     /etc/letsencrypt/live/people-ia.com-0001/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/people-ia.com-0001/privkey.pem;
    include /etc/letsencrypt/options-ssl-nginx.conf;
    ssl_dhparam /etc/letsencrypt/ssl-dhparams.pem;

    # Body size: ingest may receive bulk entity JSON.
    client_max_body_size 50m;

    access_log /var/log/nginx/ume-access.log;
    error_log  /var/log/nginx/ume-error.log;

    # ── Security headers (applied to every proxied response) ────────────
    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains; preload" always;
    add_header X-Content-Type-Options    "nosniff" always;
    add_header X-Frame-Options           "DENY" always;
    add_header Referrer-Policy           "no-referrer" always;
    add_header Permissions-Policy        "geolocation=(), microphone=(), camera=()" always;
    proxy_hide_header X-Powered-By;        # don't leak "Next.js" / "Fastify"

    # ── /health probe (no auth, no rate limit) ──────────────────────────
    location = /health {
        access_log off;
        proxy_pass http://ume_manage/health;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
    }

    # ── /ingest/ (ume-ingest) — public first-write ───────────────────────
    location /ingest/ {
        proxy_pass         http://ume_ingest/ingest/;
        proxy_http_version 1.1;
        proxy_set_header   Host              $host;
        proxy_set_header   X-Real-IP         $remote_addr;
        proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
        proxy_set_header   X-Forwarded-Proto $scheme;
        proxy_read_timeout 60s;
    }

    # ── /manage/ (ume-management-core) ──────────────────────────────────
    location /manage/ {
        proxy_pass         http://ume_manage/;
        proxy_http_version 1.1;
        proxy_set_header   Host              $host;
        proxy_set_header   X-Tenant-ID       $http_x_tenant_id;
        proxy_set_header   X-User-ID         $http_x_user_id;
        proxy_set_header   Authorization     $http_authorization;
        proxy_set_header   X-Real-IP         $remote_addr;
        proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
        proxy_set_header   X-Forwarded-Proto $scheme;
        proxy_read_timeout 30s;
    }

    # ── /explore/ (ume-explorer-ui) — Next.js with basePath=/explore ─────
    location ^~ /explore {
        proxy_pass         http://ume_explorer;
        proxy_http_version 1.1;
        proxy_set_header   Host              $host;
        proxy_set_header   X-Tenant-ID       $http_x_tenant_id;
        proxy_set_header   X-User-ID         $http_x_user_id;
        proxy_set_header   Authorization     $http_authorization;
        proxy_set_header   X-Real-IP         $remote_addr;
        proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
        proxy_set_header   X-Forwarded-Proto $scheme;
        proxy_read_timeout 30s;
    }

    # ── /agent/ (ume-management-agent) ───────────────────────────────────
    # Rate-limited chat endpoint first (more specific, exact match wins over
    # the prefix location below); everything else under /agent/ is unthrottled.
    location = /agent/api/v1/chat {
        limit_req zone=ume_chat burst=5 nodelay;
        limit_req_status 429;
        proxy_pass         http://ume_agent/api/v1/chat;
        proxy_http_version 1.1;
        proxy_set_header   Host              $host;
        proxy_set_header   X-Tenant-ID       $http_x_tenant_id;
        proxy_set_header   X-User-ID         $http_x_user_id;
        proxy_set_header   Authorization     $http_authorization;
        proxy_set_header   X-Real-IP         $remote_addr;
        proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
        proxy_set_header   X-Forwarded-Proto $scheme;
        proxy_read_timeout 90s;   # tool loop multi-round
    }

    location /agent/ {
        proxy_pass         http://ume_agent/;
        proxy_http_version 1.1;
        proxy_set_header   Host              $host;
        proxy_set_header   X-Tenant-ID       $http_x_tenant_id;
        proxy_set_header   X-User-ID         $http_x_user_id;
        proxy_set_header   Authorization     $http_authorization;
        proxy_set_header   X-Real-IP         $remote_addr;
        proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
        proxy_set_header   X-Forwarded-Proto $scheme;
        proxy_read_timeout 90s;
    }

    # ── Catch-all: explicit 404 (do NOT fall through to wildcard SaaS) ──
    location / {
        return 404;
        add_header Content-Type text/plain;
    }
}
