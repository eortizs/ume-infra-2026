#!/usr/bin/env bash
# End-to-end smoke test against the public host.
# Exits non-zero if any expected response is wrong.
set -uo pipefail

HOST="${HOST:-https://ume.people-ia.com}"
USER_ID=$(sudo -u ume-explorer -H bash -lc '
  /home/UME/ume-management-core/node_modules/.bin/tsx --tsconfig /home/UME/ume-management-core/tsconfig.json -e "
    import { createUUIDv7 } from \"/home/UME/ume-standard/src/index.ts\";
    console.log(createUUIDv7());
  "
')

check() {
  local name=$1; local expected=$2; shift 2
  local got
  got=$("$@")
  if [ "$got" = "$expected" ]; then
    printf "  ok  %-32s  %s\n" "$name" "$got"
  else
    printf "  FAIL %-32s  expected=%s got=%s\n" "$name" "$expected" "$got"
    FAILS=$((FAILS+1))
  fi
}

FAILS=0

echo "== Health and resource smoke =="
check "/health"               200 curl -ksS -o /dev/null -w '%{http_code}' --max-time 5 "$HOST/health"
check "/manage/health"        200 curl -ksS -o /dev/null -w '%{http_code}' --max-time 5 "$HOST/manage/health"
check "/agent/health"         200 curl -ksS -o /dev/null -w '%{http_code}' --max-time 5 "$HOST/agent/health"
check "/explore"              200 curl -ksS -o /dev/null -w '%{http_code}' --max-time 5 "$HOST/explore"
check "/ingest/"              200 curl -ksS -o /dev/null -w '%{http_code}' --max-time 5 "$HOST/ingest/"

echo "== Security headers present =="
hdr=$(curl -ksS -D - -o /dev/null "$HOST/explore" | tr -d '\r')
for h in 'strict-transport-security' 'x-content-type-options' 'x-frame-options' 'referrer-policy' 'permissions-policy'; do
  if grep -qi "^$h:" <<<"$hdr"; then
    printf "  ok  %s present\n" "$h"
  else
    printf "  FAIL %s MISSING\n" "$h"
    FAILS=$((FAILS+1))
  fi
done

echo "== GraphQL =="
code=$(curl -ksS -o /tmp/gql.json -w '%{http_code}' --max-time 5 -X POST -H 'Content-Type: application/json' \
  -H 'X-Tenant-ID: tenant_x' -H "X-User-ID: $USER_ID" --data '{"query":"{__typename}"}' "$HOST/manage/api/v1/graphql")
check "manage GraphQL 200"         200 echo "$code"
ok=$(grep -q '"__typename":"Query"' /tmp/gql.json && echo ok || echo bad)
check "GraphQL response shape" ok echo "$ok"

echo "== Chat (DeepSeek via OpenRouter) =="
code=$(curl -ksS -o /tmp/chat.json -w '%{http_code}' --max-time 45 -X POST -H 'Content-Type: application/json' \
  -H 'X-Tenant-ID: tenant_ritz_kyoto' -H "X-User-ID: $USER_ID" \
  --data "{\"message\":\"Solo di OK\",\"resolvedIds\":{}}" "$HOST/agent/api/v1/chat")
check "agent chat 200"          200 echo "$code"
ok=$(grep -q '"ok":true' /tmp/chat.json && echo ok || echo bad)
check "chat reply envelope ok"  ok echo "$ok"

if [ "$FAILS" -gt 0 ]; then
  echo
  echo "SMOKE FAILED: $FAILS check(s)"
  exit 1
fi
echo
echo "SMOKE OK"
