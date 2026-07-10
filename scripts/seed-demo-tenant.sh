#!/usr/bin/env bash
# Idempotent demo tenant seed into ume-pg (postgres:16-alpine at :54329).
# Uses createUUIDv7 from ume-standard to generate real v7 UUIDs.
set -euo pipefail

# Resolve the ume-pg container name automatically.
UMEPG=$(docker ps --format '{{.Names}}' | grep -E '^ume-pg$' | head -1)
if [ -z "$UMEPG" ]; then
  echo "ume-pg container not found" >&2
  exit 1
fi

TENANT='tenant_ritz_kyoto'

# Real UUIDv7 (postgres needs canonical UUID strings, not the example
# ones from the spec, e.g. 0190a3c2-user-... is NOT a valid UUID).
UUIDS=$(sudo -u ume-explorer -H bash -lc '
  /home/UME/ume-management-core/node_modules/.bin/tsx --tsconfig /home/UME/ume-management-core/tsconfig.json -e "
    import { createUUIDv7 } from \"/home/UME/ume-standard/src/index.ts\";
    console.log(JSON.stringify({
      user: createUUIDv7(),
      suite501: createUUIDv7(),
      bomba: createUUIDv7(),
      tina320: createUUIDv7(),
    }));
  "
')

USER_ID=$(echo "$UUIDS"     | python3 -c 'import json,sys;print(json.load(sys.stdin)["user"])')
SUITE=$(  echo "$UUIDS"     | python3 -c 'import json,sys;print(json.load(sys.stdin)["suite501"])')
BOMBA=$(  echo "$UUIDS"     | python3 -c 'import json,sys;print(json.load(sys.stdin)["bomba"])')
TINA=$(   echo "$UUIDS"     | python3 -c 'import json,sys;print(json.load(sys.stdin)["tina320"])')

echo "Seeding tenant=$TENANT"
echo "  USER_ID  = $USER_ID"
echo "  SUITE    = $SUITE  (Tina 501)"
echo "  BOMBA    = $BOMBA  (Bomba X-200)"
echo "  TINA     = $TINA   (Tina 320)"

docker exec -i "$UMEPG" psql -U ume -d ume <<SQL
BEGIN;
DELETE FROM entities WHERE tenant_id = '$TENANT';
INSERT INTO entities (id, name, type, tenant_id, lifecycle_state, created_at, updated_at, properties, markdown) VALUES
('$USER_ID', 'Agent User',  'system_user',     '$TENANT', 'created', NOW(), NOW(), '{"display_name":"Agent User"}'::jsonb, ''),
('$SUITE',   'Tina 501',    'physical_asset',  '$TENANT', 'created', NOW(), NOW(), '{}'::jsonb, ''),
('$BOMBA',   'Bomba X-200', 'physical_asset',  '$TENANT', 'created', NOW(), NOW(), '{"brand":"Acme"}'::jsonb, ''),
('$TINA',    'Tina 320',    'physical_asset',  '$TENANT', 'created', NOW(), NOW(), '{}'::jsonb, '');
INSERT INTO entity_relationships (source_id, target_id, target_type, role, direction, properties) VALUES
('$SUITE', '$BOMBA', 'physical_asset', 'contains_component', 'outgoing', '{"relevance":"high","criticality_score":0.4}'::jsonb);
COMMIT;
SQL
