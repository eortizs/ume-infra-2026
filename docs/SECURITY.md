# Security

## Tenant isolation

- All Fastify services (ume-manage, ume-agent) bind tenant context from
  `X-Tenant-ID` and `X-User-ID` headers. Tools cannot override these — the
  `LlmClient` interface has no parameter for tenant, and the OpenAI tool
  spec doesn't expose one.
- `ume-management-core` always filters GraphQL reads by tenant in resolvers;
  cross-tenant id queries return `null`.
- `execute_move_component` requires the `currentParentId` to currently own
  the edge; orphan tenant records cannot be reached.

## File permissions

- `/etc/ume/*.env` is 0640, owned by the corresponding service user.
- `node_modules` and source code are world-readable; only root writes.
- `OpenRouter API key` and `LLM model id` live in the env file, not in
  process args or argv.

## systemd hardening (per service)

- `NoNewPrivileges=true`
- `ProtectSystem=strict`, `ProtectHome=read-only`
- `PrivateTmp=true`
- `RestrictNamespaces`, `RestrictRealtime`, `RestrictSUIDSGID=true`
- `LockPersonality=true`
- `SystemCallFilter=@system-service` with `SystemCallErrorNumber=EPERM`
- `ProtectKernelTunables/Modules/Logs/Hostname/ControlGroups=true`
- `PrivateNetwork=false` (services need loopback to talk to ume-pg)
- `MemoryDenyWriteExecute=false` (Next.js runtime needs JIT-adjacent ops)
- `LimitNOFILE=65536`, `LimitNPROC=512`, `TasksMax=2048`

## nginx hardening

- HSTS preload (`Strict-Transport-Security: max-age=31536000; includeSubDomains; preload`).
- `X-Frame-Options: DENY`, `X-Content-Type-Options: nosniff`,
  `Referrer-Policy: no-referrer`, `Permissions-Policy: geolocation=(), microphone=(), camera=()`.
- `proxy_hide_header X-Powered-By` strips "Next.js"/"Fastify".
- TLS 1.2+ via `options-ssl-nginx.conf` (system default secure profile).
- `/agent/api/v1/chat` rate-limited (`limit_req zone=ume_chat:10m rate=10r/m`
  with `burst=5 nodelay`).

## What is NOT yet hardened (gaps)

- No SSE/WebSocket for the agent (deferred to P2).
- No strict JWT verification (`MANAGE_STRICT_AUTH=1` deferred to manage-core P3).
- Cloudflare Access policy still allows public IP access to ume.people-ia.com;
  identity is bound by the agent's own header trust. Consider adding a
  Cloudflare Access policy or Zero Trust rule that issues a JWT in
  `Authorization` before the request hits nginx.
