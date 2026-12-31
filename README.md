# ProxyPerk Chat (Python rebuild)

Standalone FastAPI chat service replacing the WordPress chat plugin.
Target: aikitpedia.com (CyberPanel pydev account). WordPress files and DB are never touched.

## Honest status (real vs stub)

| Area | State |
|---|---|
| Repo layout, Docker dev env, Makefile | working |
| /healthz with real DB SELECT 1 check | working (reports db: unavailable without DB) |
| SQLAlchemy models + Alembic migration 001 (incl. required indexes) | written; verified up/down in CI |
| Visitor handshake (random token + 1-year httpOnly cookie) | working |
| Visitor start/send/poll and auth login/logout/me | STUBS: responses carry "stub": true. DB wiring + argon2 + rate limits land in Phase 1 completion |
| SSE /visitor/stream | heartbeats only; real fan-out in Phase 3 |
| Widget (single-tag embed, SSE to long-poll fallback, hidden/closed = zero requests) | shell working; identity/upload/verify UI pending Phase 1 APIs |
| Operator PWA, push, CRM/shop/etc. | not started (Phases 3-5) |

Do not deploy to production yet. Phase 1 Definition of Done (message persists, operator sees it) is not met until stubs are wired to the DB.

## Local dev (Docker)

    cp .env.example .env          # adjust values; never commit .env
    docker compose up --build     # or: make dev
    docker compose exec app alembic upgrade head   # or: make migrate
    curl localhost:8000/healthz   # expect status ok + db ok

Widget demo: http://localhost:8000/static/widget/demo.html
Mailpit UI (dev SMTP): http://localhost:8025

## Local dev (venv, no Docker)

    python3.11 -m venv venv && . venv/bin/activate
    pip install -e ".[dev]"
    cp .env.example .env
    pytest -v                     # or: make test
    uvicorn app.main:app --reload

## Widget embed (one tag; CSS auto-injected)

    <script src="https://YOUR-HOST/static/widget/widget.js"
            data-api="https://YOUR-HOST/api/v1"
            data-site-key="YOUR_SITE_KEY" defer></script>

Events: pp-chat:open/close/toggle. Deep link: ?pp_chat=open.

## Security rules (non-negotiable)

- Secrets live in .env (mode 600) only. Never commit .env, tokens, or passwords.
- .gitignore blocks .env* (except .env.example).
- Production guard: app refuses to start with default SECRET_KEY or insecure cookies when ENV=production.
- No WordPress file/DB access, ever. Separate DB (chatapp_db), separate process, port 8000 behind OLS.

## Phases

0 repo/dev-env -> 1 data + visitor API + auth (NEXT: wire stubs to DB) -> 2 widget full ->
3 operator PWA core -> 4 push/settings -> 5 CRM/tickets/shop/AI/etc -> 6 importer + cutover + load test.
