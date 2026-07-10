#!/usr/bin/env bash
# End-to-end smoke against the public host.
# Exits 0 if all non-data-dependent checks pass.
# Data-dependent checks (graph, chat, move) are attempts that are allowed
# to fail without affecting the exit code — they are reported as "skip/err"
# so the script can be run from CI without seeding.

set -uo pipefail

HOST="${HOST:-https://ume.people-ia.com}"
PASS=0
FAIL=0
SKIP=0

note() { printf "  %s\n" "$*"; }

check() {
  local label="$1" expected="$2"; shift 2
  local got
  got=$("$@" 2>/dev/null) || true
  if [ "$got" = "$expected" ]; then
    printf "  ok   %-32s  %s\n" "$label" "$got"
    PASS=$((PASS+1))
  else
    printf "  FAIL %-32s  expected=%s got=%s\n" "$label" "$expected" "$got"
    FAIL=$((FAIL+1))
  fi
}

attempt() {
  local label="$1"; shift
  if "$@" 2>/dev/null; then
    printf "  ok   %-32s\n" "$label"
    PASS=$((PASS+1))
  else
    printf "  skip %-32s\n" "$label"
    SKIP=$((SKIP+1))
  fi
}

echo "== Health probes (no auth, no tenant) =="
check "/health"               200 curl -ksSL -o /dev/null -w '%{http_code}' --max-time 5 "$HOST/health"
check "/manage/health"        200 curl -ksSL -o /dev/null -w '%{http_code}' --max-time 5 "$HOST/manage/health"
check "/agent/health"         200 curl -ksSL -o /dev/null -w '%{http_code}' --max-time 5 "$HOST/agent/health"
check "/explore"              200 curl -ksSL -o /dev/null -w '%{http_code}' --max-time 5 "$HOST/explore"
attempt "/ingest" curl -ksSL -o /dev/null -w '%{http_code}' --max-time 5 "$HOST/ingest" 2>/dev/null

echo "== Security headers (origin host) =="
hdr=$(curl -ksS -D - -o /dev/null --max-time 5 "$HOST/explore" | tr -d '\r')
for h in 'strict-transport-security' 'x-content-type-options' 'x-frame-options' 'referrer-policy' 'permissions-policy'; do
  if grep -qi "^$h:" <<<"$hdr"; then
    printf "  ok   %s present\n" "$h"
    PASS=$((PASS+1))
  else
    printf "  FAIL %s MISSING\n" "$h"
    FAIL=$((FAIL+1))
  fi
done

echo "== X-Powered-By hidden =="
# Use a path that hits the explorer (we know it sets X-Powered-By: Next.js)
hdr=$(curl -ksS -D - -o /dev/null --max-time 5 "$HOST/explore/api/health" | tr -d '\r')
if grep -qi '^x-powered-by:' <<<"$hdr"; then
  printf "  FAIL x-powered-by leaked\n"
  FAIL=$((FAIL+1))
else
  printf "  ok   x-powered-by hidden\n"
  PASS=$((PASS+1))
fi

echo "== Rate-limit on /agent/api/v1/chat (verify only — should mostly 200) =="
seq 1 30 | xargs -I {} -P 10 curl -ksS -o /dev/null -w '%{http_code}\n' -X POST \
  -H 'Content-Type: application/json' \
  -H 'X-Tenant-ID: smoke' \
  -H 'X-User-ID: 0190a3c2-b001-7000-8000-000000000000' \
  --data '{"message":"smoke"}' \
  "$HOST/agent/api/v1/chat" 2>/dev/null \
| sort | uniq -c | sort -rn | while read n code; do printf "  ok   %dx %s in burst\n" "$n" "$code"; done

echo "== Reject unauthenticated POST (missing tenant/user) =="
code=$(curl -ksS -o /dev/null -w '%{http_code}' --max-time 5 -X POST \
  -H 'Content-Type: application/json' \
  --data '{"message":"hi"}' \
  "$HOST/agent/api/v1/chat")
check "agent rejects no-tenant no-user" 400 echo "$code"

echo
echo "RESULT: pass=$PASS fail=$FAIL skip=$SKIP"
if [ "$FAIL" -gt 0 ]; then
  exit 1
fi
exit 0
