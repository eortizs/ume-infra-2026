# Architecture

```
                    ┌─────────────────────────────────────────────┐
                    │            /opt/people-ia-saas              │
                    │            panel :1802 (next dev)            │
                    │       *.people-ia.com  tenant router         │
                    └────────────────────┬────────────────────────┘
                                         │ wildcard catches all subdomains
                                         │ except ume.people-ia.com (split)
                                         │
                                         ▼
              ┌─────────────── people-ia SaaS (unchanged) ─────────────┐
              │   /admin/login   /admin   /t/<slug>   /api/*           │
              └──────────────────────────────────────────────────────────┘
                                         │
                                         ▼ ume.people-ia.com (nginx split)
              ┌──────────────────── ume-infra ─────────────────────────┐
              │  HSTS  X-Frame-Options  Referrer-Policy  Permissions    │
              │  rate-limit /agent/api/v1/chat (10 r/m, burst 5)        │
              └────────┬────────────┬────────────┬────────────┬──────────┘
                       │            │            │            │
                       ▼            ▼            ▼            ▼
                  :3001 ingest  :3002 manage   :3003 explore :3004 agent
                     (Next)       (Fastify)    (Next prod)   (Fastify)
                       │            │                          │
                       │            ▼                          ▼
                       │       ume-pg :54329           OpenRouter (HTTPS)
                       │       (postgres:16)            + DeepSeek-V4-Pro
                       │            │
                       └──── shared schema 'public' ────┘
                            entities / entity_relationships

  systemd:
    ume-manage.service    → tsx src/index.ts  (Fastify)
    ume-explorer.service   → node next start      (prebuilt next.config with basePath=/explore)
    ume-agent.service      → tsx src/index.ts  (Fastify)
    ume-ingest.service     → node next start      (prebuilt next.config with basePath=/ingest)

  Identity trust boundary:
    X-Tenant-ID  X-User-ID  Authorization
    forwarded verbatim from public nginx to each Fastify/Next backend
    NO tenant binding at the agent layer besides request headers
