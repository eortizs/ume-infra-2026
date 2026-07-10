#!/usr/bin/env bash
# Bootstrap script: install + enable ume-{manage,explorer,agent,ingest}
# systemd units, link nginx site, validate. Idempotent.
#
# Assumes:
#   - /home/UME/{ume-management-core,ume-explorer-ui,ume-management-agent,ume-ingest}
#   - /etc/letsencrypt/live/people-ia.com-0001/ cert present
#   - ume-pg running on 127.0.0.1:54329 (postgres://ume:ume@...)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

step() { printf "\n\033[1;34m==>\033[0m %s\n" "$*"; }

# 1. service users (idempotent)
step "Create service users"
for u in ume-manage ume-explorer ume-agent ume-ingest; do
  id "$u" >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin "$u"
done

# 2. install envfiles
step "Install envfiles to /etc/ume"
install -d -m 0750 /etc/ume
for s in manage explorer agent ingest; do
  install -m 0640 -o $s -g $s "$ROOT/env/ume-$s.env.template" "/etc/ume/ume-$s.env"
done
echo "ACTION REQUIRED: edit /etc/ume/*.env and fill OPENROUTER_API_KEY before starting services."

# 3. pre-start: build Next.js apps with NEXT_PUBLIC_BASE_PATH so basePath is baked in
step "Build Next.js apps with basePath"
build_next() {
  local dir="$1" basepath="$2" user="$3"
  echo "  - $dir @ basePath=$basepath (as $user)"
  chown -R $user:$user "/home/UME/$(basename "$dir")"
  sudo -u $user -H bash -lc "cd '$dir' && rm -rf .next && NEXT_PUBLIC_BASE_PATH='$basepath' MANAGE_BASE_URL='${MANAGE_BASE_URL:-http://127.0.0.1:3002}' ./node_modules/.bin/next build"
}
build_next /home/UME/ume-explorer-ui /explore ume-explorer
build_next /home/UME/ume-ingest    /ingest ume-ingest

# 4. systemd units
step "Install systemd units"
install -m 0644 "$ROOT"/systemd/ume-*.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable ume-manage.service ume-explorer.service ume-agent.service ume-ingest.service

# 5. nginx site
step "Install nginx site"
install -m 0644 "$ROOT/nginx/ume.people-ia.com" /etc/nginx/sites-available/
ln -sf /etc/nginx/sites-available/ume.people-ia.com /etc/nginx/sites-enabled/ume.people-ia.com

# 6. validate + reload
step "Validate nginx + reload"
nginx -t
systemctl reload nginx

step "Start services (only after filling /etc/ume/*.env with real OPENROUTER_API_KEY)"
systemctl start ume-manage.service ume-explorer.service ume-agent.service ume-ingest.service
sleep 3
for s in ume-manage ume-explorer ume-agent ume-ingest; do
  status=$(systemctl is-active $s.service || true)
  echo "  - $s: $status"
done

step "Smoke"
curl -ksS -o /dev/null -w "  https://ume.people-ia.com/manage/health  -> %{http_code}\n" --max-time 5 https://ume.people-ia.com/manage/health
curl -ksS -o /dev/null -w "  https://ume.people-ia.com/agent/health   -> %{http_code}\n" --max-time 5 https://ume.people-ia.com/agent/health
curl -ksS -o /dev/null -w "  https://ume.people-ia.com/explore       -> %{http_code}\n" --max-time 5 https://ume.people-ia.com/explore
curl -ksS -o /dev/null -w "  https://ume.people-ia.com/ingest/       -> %{http_code}\n" --max-time 5 https://ume.people-ia.com/ingest/
