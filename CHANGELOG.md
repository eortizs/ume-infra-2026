# CHANGELOG

## 0.1.0-stack (2026-07-10)

Operational release of the UME ecosystem behind `ume.people-ia.com`.

- 4 systemd units (ume-manage, -explorer, -agent, -ingest) with per-service
  users, environment files under `/etc/ume/`, full systemd hardening.
- Reverse-proxy site `/etc/nginx/sites-available/ume.people-ia.com` separated
  from `people-ia.com` so the wildcard SaaS tenant router no longer captures
  the UME subdomain.
- Security headers: HSTS, X-Content-Type-Options, X-Frame-Options,
  Referrer-Policy, Permissions-Policy; `X-Powered-By` stripped.
- Rate-limit zone for `/agent/api/v1/chat` (10 req/min, burst 5).
- Idempotent bootstrap script (`scripts/bootstrap-ume-stack.sh`).
- Demo seed script (`scripts/seed-demo-tenant.sh`).
- End-to-end smoke test (`tests/smoke.sh`).

See `docs/ARCHITECTURE.md` for the layered topology.
