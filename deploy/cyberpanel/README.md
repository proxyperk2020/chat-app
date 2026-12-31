# OLS reverse proxy (Phase 6 - TEMPLATE)

Public traffic stays on 80/443 (OpenLiteSpeed). Proxy these contexts to 127.0.0.1:8000:
- /chat-app/ (operator PWA, Phase 3+)
- /api/ (JSON API)
- /static/widget/ (widget assets)
- /healthz

Requirements:
- Disable response buffering for /api/v1/visitor/stream and /operator/stream (SSE).
  The app already sends X-Accel-Buffering: no and Cache-Control: no-cache.
- Never page-cache /chat-app/ or any /api/ response.
- Validate: curl -N "https://aikitpedia.com/api/v1/visitor/stream?token=x" (heartbeats every 25s).

Exact OLS context config is written during Phase 6 against the live panel (pydev account).
