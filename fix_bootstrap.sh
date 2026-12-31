#!/usr/bin/env bash
set -euo pipefail
mkdir -p app/api/v1 app/core app/static/widget migrations/versions tests deploy/systemd deploy/cyberpanel deploy/nginx

# Makefile via printf (real tabs guaranteed)
printf '.PHONY: dev migrate test lint downgrade\n\ndev:\n\tdocker compose up --build\n\nmigrate:\n\tdocker compose exec app alembic upgrade head\n\ndowngrade:\n\tdocker compose exec app alembic downgrade -1\n\ntest:\n\tpytest tests/ -v\n\nlint:\n\truff check .\n' > Makefile

cat > .gitignore << 'EOF'
# Python
__pycache__/
*.py[cod]
*.egg-info/
build/
dist/
.eggs/
venv/
env/
.venv/

# Secrets — NEVER commit
.env
.env.*
!.env.example

# IDE / OS
.vscode/
.idea/
*.swp
.DS_Store
Thumbs.db

# Project
uploads/
*.log
.pytest_cache/
.ruff_cache/
EOF

cat > pyproject.toml << 'EOF'
[build-system]
requires = ["setuptools>=68.0", "wheel"]
build-backend = "setuptools.build_meta"

[project]
name = "proxyperk-chat"
version = "0.2.1"
description = "Standalone Python chat service for ProxyPerk (WordPress-free)"
requires-python = ">=3.11"
dependencies = [
    "fastapi>=0.109.0",
    "uvicorn[standard]>=0.27.0",
    "sqlalchemy>=2.0.0",
    "alembic>=1.13.0",
    "pymysql>=1.1.0",
    "cryptography>=41.0.0",
    "pydantic>=2.5.0",
    "pydantic-settings>=2.1.0",
    "python-multipart>=0.0.6",
    "jinja2>=3.1.0",
    "argon2-cffi>=23.1.0",
    "redis>=5.0.0",
]

[project.optional-dependencies]
dev = ["pytest>=7.4.0", "httpx>=0.26.0", "ruff>=0.1.0"]

[tool.setuptools.packages.find]
include = ["app*"]

[tool.pytest.ini_options]
pythonpath = ["."]
testpaths = ["tests"]

[tool.ruff]
line-length = 110
target-version = "py311"
EOF

cat > Dockerfile << 'EOF'
FROM python:3.11-slim
WORKDIR /app
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
COPY pyproject.toml ./
COPY app ./app
RUN pip install --no-cache-dir .
COPY . .
EXPOSE 8000
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
EOF

cat > docker-compose.yml << 'EOF'
services:
  db:
    image: mariadb:10.11
    restart: unless-stopped
    environment:
      MYSQL_ROOT_PASSWORD: rootpassword
      MYSQL_DATABASE: chatapp_db
      MYSQL_USER: chatapp_user
      MYSQL_PASSWORD: chatapp_password
    ports: ["3306:3306"]
    volumes: ["db_data:/var/lib/mysql"]
    healthcheck:
      test: ["CMD", "healthcheck.sh", "--connect", "--innodb_initialized"]
      interval: 5s
      timeout: 3s
      retries: 20

  redis:
    image: redis:7-alpine
    restart: unless-stopped
    ports: ["6379:6379"]

  mailpit:
    image: axllent/mailpit:latest
    restart: unless-stopped
    ports: ["1025:1025", "8025:8025"]

  app:
    build: .
    command: uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
    volumes: [".:/app"]
    ports: ["8000:8000"]
    environment:
      DATABASE_URL: mysql+pymysql://chatapp_user:chatapp_password@db/chatapp_db
      REDIS_URL: redis://redis:6379/0
      SECRET_KEY: dev-secret-key-change-in-production
      ENV: development
      COOKIE_SECURE: "false"
      SMTP_HOST: mailpit
      SMTP_PORT: "1025"
    depends_on:
      db:
        condition: service_healthy
      redis:
        condition: service_started

volumes:
  db_data:
EOF

cat > .env.example << 'EOF'
# Copy to .env (mode 600). NEVER commit .env.
ENV=development
DATABASE_URL=mysql+pymysql://chatapp_user:chatapp_password@localhost/chatapp_db
REDIS_URL=redis://localhost:6379/0
SECRET_KEY=change-me-generate-with-secrets.token_urlsafe(48)
COOKIE_SECURE=true
VAPID_PUBLIC_KEY=
VAPID_PRIVATE_KEY=
APP_SLUG=chat-app
ALLOWED_ORIGINS=https://aikitpedia.com
SMTP_HOST=localhost
SMTP_PORT=587
SMTP_USER=
SMTP_PASSWORD=
SUPPORT_EMAIL=support@aikitpedia.com
EOF

cat > migrations/env.py << 'EOF'
from logging.config import fileConfig
from sqlalchemy import engine_from_config, pool
from alembic import context

from app.core.config import settings
from app.models.base import Base
import app.models  # noqa: F401  (registers all models on Base.metadata)

config = context.config
if config.config_file_name is not None:
    fileConfig(config.config_file_name)

config.set_main_option("sqlalchemy.url", settings.DATABASE_URL)
target_metadata = Base.metadata


def run_migrations_offline():
    context.configure(
        url=settings.DATABASE_URL,
        target_metadata=target_metadata,
        literal_binds=True,
        dialect_opts={"paramstyle": "named"},
    )
    with context.begin_transaction():
        context.run_migrations()


def run_migrations_online():
    connectable = engine_from_config(
        config.get_section(config.config_ini_section),
        prefix="sqlalchemy.",
        poolclass=pool.NullPool,
    )
    with connectable.connect() as connection:
        context.configure(connection=connection, target_metadata=target_metadata)
        with context.begin_transaction():
            context.run_migrations()


if context.is_offline_mode():
    run_migrations_offline()
else:
    run_migrations_online()
EOF

cat > migrations/script.py.mako << 'MAKO'
"""${message}

Revision ID: ${up_revision}
Revises: ${down_revision | comma,n}
Create Date: ${create_date}
"""
from alembic import op
import sqlalchemy as sa
${imports if imports else ""}

revision = ${repr(up_revision)}
down_revision = ${repr(down_revision)}
branch_labels = ${repr(branch_labels)}
depends_on = ${repr(depends_on)}


def upgrade():
    ${upgrades if upgrades else "pass"}


def downgrade():
    ${downgrades if downgrades else "pass"}
MAKO

cat > app/core/config.py << 'EOF'
from pydantic import model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    ENV: str = "development"
    DATABASE_URL: str = "mysql+pymysql://chatapp_user:chatapp_password@localhost/chatapp_db"
    REDIS_URL: str | None = None
    SECRET_KEY: str = "dev-insecure-change-me"
    COOKIE_SECURE: bool = False
    VAPID_PUBLIC_KEY: str = ""
    VAPID_PRIVATE_KEY: str = ""
    APP_SLUG: str = "chat-app"
    ALLOWED_ORIGINS: str = "*"
    SMTP_HOST: str = "localhost"
    SMTP_PORT: int = 587
    SMTP_USER: str = ""
    SMTP_PASSWORD: str = ""
    SUPPORT_EMAIL: str = ""

    @model_validator(mode="after")
    def _production_guard(self):
        if self.ENV == "production":
            if self.SECRET_KEY in ("dev-insecure-change-me", "dev-secret-key-change-in-production"):
                raise ValueError("SECRET_KEY must be a strong random value in production")
            if not self.COOKIE_SECURE:
                raise ValueError("COOKIE_SECURE must be true in production (HTTPS)")
        return self


settings = Settings()
EOF

cat > app/core/database.py << 'EOF'
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker

from app.core.config import settings

_connect_args = {"connect_timeout": 3} if settings.DATABASE_URL.startswith("mysql") else {}
engine = create_engine(settings.DATABASE_URL, pool_pre_ping=True, connect_args=_connect_args)
SessionLocal = sessionmaker(bind=engine, autocommit=False, autoflush=False)


def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
EOF

cat > app/main.py << 'EOF'
from pathlib import Path

from fastapi import FastAPI
from fastapi.staticfiles import StaticFiles
from sqlalchemy import text

from app.api.v1 import auth, stream, visitor
from app.core.database import engine

app = FastAPI(title="ProxyPerk Chat", version="0.2.1")

app.include_router(visitor.router, prefix="/api/v1/visitor", tags=["Visitor"])
app.include_router(auth.router, prefix="/api/v1/auth", tags=["Auth"])
app.include_router(stream.router, prefix="/api/v1", tags=["Stream"])

STATIC_DIR = Path(__file__).resolve().parent / "static"
app.mount("/static/widget", StaticFiles(directory=STATIC_DIR / "widget"), name="widget")


@app.get("/healthz")
def healthz():
    """Liveness + real DB connectivity check (SELECT 1)."""
    try:
        with engine.connect() as conn:
            conn.execute(text("SELECT 1"))
        db = "ok"
    except Exception:
        db = "unavailable"
    return {
        "status": "ok" if db == "ok" else "degraded",
        "db": db,
        "service": "proxyperk-chat",
        "version": app.version,
    }
EOF

cat > app/api/v1/visitor.py << 'EOF'
"""Visitor API.

STATUS: handshake issues a real random token + httpOnly cookie.
start/send/poll are STUBS (marked "stub": true) until Phase 1 DB wiring lands.
"""
import secrets

from fastapi import APIRouter, Response
from pydantic import BaseModel

from app.core.config import settings

router = APIRouter()

COOKIE_NAME = "pp_visitor"
COOKIE_MAX_AGE = 365 * 24 * 3600  # 1 year


class HandshakeRequest(BaseModel):
    site_key: str


class HandshakeResponse(BaseModel):
    visitor_token: str


@router.post("/handshake", response_model=HandshakeResponse)
def handshake(req: HandshakeRequest, response: Response):
    # TODO(phase1): validate site_key against allowed sites/settings.
    token = secrets.token_urlsafe(32)
    response.set_cookie(
        COOKIE_NAME, token,
        max_age=COOKIE_MAX_AGE, httponly=True,
        secure=settings.COOKIE_SECURE, samesite="lax", path="/",
    )
    return {"visitor_token": token}


class StartRequest(BaseModel):
    visitor_token: str
    name: str | None = None
    email: str | None = None
    page_url: str | None = None


@router.post("/start")
def start_conversation(req: StartRequest):
    # TODO(phase1): create/resume conversation in DB via get_db().
    return {"stub": True, "status": "started", "conversation_id": None}


class SendRequest(BaseModel):
    visitor_token: str
    conversation_id: int | None = None
    body: str


@router.post("/send")
def send_message(req: SendRequest):
    # TODO(phase1): persist message, bump unread counters, fan out to SSE.
    return {"stub": True, "status": "queued"}


@router.get("/poll")
def poll(after_id: int = 0, token: str | None = None):
    # TODO(phase1): real long-poll (hold up to 25s, return new messages).
    return {"stub": True, "messages": []}
EOF

cat > app/api/v1/auth.py << 'EOF'
"""Operator auth API.

STATUS: STUBS ONLY — every response carries "stub": true.
Real argon2 hashing, session cookies, CSRF and rate limiting (5/10min/IP)
land in Phase 1 security wiring. DO NOT use in production as-is.
"""
from fastapi import APIRouter
from pydantic import BaseModel

router = APIRouter()


class LoginRequest(BaseModel):
    username: str
    password: str


@router.post("/login")
def login(req: LoginRequest):
    # TODO(phase1): argon2 verify, rate limit, signed httpOnly session cookie.
    return {"stub": True, "status": "not_implemented"}


@router.post("/logout")
def logout():
    return {"stub": True, "status": "not_implemented"}


@router.get("/me")
def get_me():
    return {"stub": True, "status": "not_implemented"}
EOF

cat > app/api/v1/stream.py << 'EOF'
"""SSE endpoint.

Phase 3 will add real event fan-out (Redis pub/sub or DB tail).
For now it emits ONLY heartbeats (type=heartbeat) so proxies/clients can
verify the pipe. Clients must ignore heartbeat events.
"""
import asyncio
import json

from fastapi import APIRouter, Request
from fastapi.responses import StreamingResponse

router = APIRouter()
HEARTBEAT_SECONDS = 25


@router.get("/visitor/stream")
async def visitor_stream(request: Request, token: str):
    async def event_generator():
        while not await request.is_disconnected():
            yield f"data: {json.dumps({'type': 'heartbeat'})}\n\n"
            await asyncio.sleep(HEARTBEAT_SECONDS)

    return StreamingResponse(
        event_generator(),
        media_type="text/event-stream",
        headers={
            "Cache-Control": "no-cache",
            "Connection": "keep-alive",
            "X-Accel-Buffering": "no",  # disable proxy buffering (OLS/nginx)
        },
    )
EOF

cat > app/static/widget/widget.js << 'EOF'
/*! ProxyPerk Chat widget v0.2.1 — framework-free, single <script> embed.
 * Fixes vs first bootstrap: heartbeat events ignored; optimistic sends no longer
 * poison lastId; hidden tab / closed panel = ZERO chat requests; CSS auto-injected.
 * NOTE: identity form, uploads, verification UI land with Phase 1 API completion.
 */
(function () {
  'use strict';
  var SCRIPT = document.currentScript;
  var API = (SCRIPT && SCRIPT.dataset.api) || window.PROXYPERK_CHAT_API || '/api/v1';
  var SITE_KEY = (SCRIPT && SCRIPT.dataset.siteKey) || window.PROXYPERK_CHAT_SITE_KEY || 'default';

  if (SCRIPT && SCRIPT.src && !document.getElementById('pp-chat-css')) {
    var l = document.createElement('link');
    l.id = 'pp-chat-css'; l.rel = 'stylesheet';
    l.href = SCRIPT.src.replace(/widget\.js(\?.*)?$/, 'widget.css');
    document.head.appendChild(l);
  }

  class PPChat {
    constructor() {
      this.isOpen = false;
      this.token = localStorage.getItem('pp_visitor_token');
      this.cid = null;
      this.es = null;
      this.pollTimer = null;
      this.lastId = 0;
      this.render();
      this.bind();
      if (new URLSearchParams(location.search).get('pp_chat') === 'open') this.open();
    }

    render() {
      var b = document.createElement('button');
      b.id = 'pp-chat-launcher';
      b.setAttribute('aria-label', 'Open chat');
      b.setAttribute('aria-expanded', 'false');
      b.innerHTML = '<svg width="24" height="24" fill="none" stroke="currentColor" viewBox="0 0 24 24" aria-hidden="true"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M8 10h.01M12 10h.01M16 10h.01M9 16H5a2 2 0 01-2-2V6a2 2 0 012-2h14a2 2 0 012 2v8a2 2 0 01-2 2h-5l-5 5v-5z"/></svg>';
      document.body.appendChild(b);

      var p = document.createElement('div');
      p.id = 'pp-chat-panel';
      p.hidden = true;
      p.setAttribute('role', 'dialog');
      p.setAttribute('aria-modal', 'true');
      p.setAttribute('aria-label', 'Chat with us');
      p.innerHTML =
        '<header><span>Chat with us</span><button id="pp-chat-close" aria-label="Close chat">&times;</button></header>' +
        '<div id="pp-chat-messages" aria-live="polite"></div>' +
        '<form id="pp-chat-form"><input id="pp-chat-input" type="text" placeholder="Type a message..." autocomplete="off" required /><button type="submit" aria-label="Send">&#10148;</button></form>';
      document.body.appendChild(p);
    }

    bind() {
      var self = this;
      document.getElementById('pp-chat-launcher').addEventListener('click', function () { self.toggle(); });
      document.getElementById('pp-chat-close').addEventListener('click', function () { self.close(); });
      document.getElementById('pp-chat-form').addEventListener('submit', function (e) {
        e.preventDefault();
        var inp = document.getElementById('pp-chat-input');
        self.send(inp.value);
        inp.value = '';
        inp.focus();
      });
      document.addEventListener('keydown', function (e) {
        if (e.key === 'Escape' && self.isOpen) self.close();
      });
      // Hidden tab = zero chat requests (acceptance criterion).
      document.addEventListener('visibilitychange', function () {
        if (document.hidden) { self.disconnect(); self.stopPolling(); }
        else if (self.isOpen) { self.connect(); }
      });
    }

    emit(name) { document.dispatchEvent(new CustomEvent('pp-chat:' + name)); }
    toggle() { this.isOpen ? this.close() : this.open(); this.emit('toggle'); }

    async open() {
      if (this.isOpen) return;
      this.isOpen = true;
      document.getElementById('pp-chat-panel').hidden = false;
      document.getElementById('pp-chat-launcher').setAttribute('aria-expanded', 'true');
      document.getElementById('pp-chat-input').focus();
      this.emit('open');
      await this.ensureToken();   // lazy handshake: closed widget never calls the API
      this.connect();
    }

    close() {
      if (!this.isOpen) return;
      this.isOpen = false;
      document.getElementById('pp-chat-panel').hidden = true;
      document.getElementById('pp-chat-launcher').setAttribute('aria-expanded', 'false');
      document.getElementById('pp-chat-launcher').focus();
      this.disconnect();
      this.stopPolling();
      this.emit('close');
    }

    async ensureToken() {
      if (this.token) return;
      try {
        var r = await fetch(API + '/visitor/handshake', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          credentials: 'include',
          body: JSON.stringify({ site_key: SITE_KEY })
        });
        var d = await r.json();
        this.token = d.visitor_token;
        localStorage.setItem('pp_visitor_token', this.token);
      } catch (e) { /* offline: retry on next open */ }
    }

    connect() {
      if (!this.isOpen || document.hidden || this.es || this.pollTimer) return;
      var self = this;
      if (window.EventSource && this.token) {
        this.es = new EventSource(API + '/visitor/stream?token=' + encodeURIComponent(this.token));
        this.es.onmessage = function (e) {
          try { self.onMessage(JSON.parse(e.data)); } catch (err) { /* ignore malformed */ }
        };
        this.es.onerror = function () {
          self.disconnect();
          self.startPolling(); // fallback: 25s long-poll on same service
        };
      } else {
        this.startPolling();
      }
    }

    disconnect() { if (this.es) { this.es.close(); this.es = null; } }
    stopPolling() { if (this.pollTimer) { clearTimeout(this.pollTimer); this.pollTimer = null; } }

    startPolling() {
      if (!this.isOpen || document.hidden || this.pollTimer) return;
      var self = this;
      fetch(API + '/visitor/poll?after_id=' + this.lastId + '&token=' + encodeURIComponent(this.token || ''))
        .then(function (r) { return r.json(); })
        .then(function (d) {
          (d.messages || []).forEach(function (m) { self.onMessage(m); });
          self.pollTimer = setTimeout(function () { self.pollTimer = null; self.startPolling(); }, 100);
        })
        .catch(function () {
          self.pollTimer = setTimeout(function () { self.pollTimer = null; self.startPolling(); }, 5000);
        });
    }

    onMessage(m) {
      // Ignore heartbeats / events without a numeric server id (bug fix).
      if (!m || m.type === 'heartbeat' || typeof m.id !== 'number') return;
      if (m.id <= this.lastId) return;
      this.lastId = m.id;
      this.renderMsg(m.sender, m.body);
    }

    renderMsg(sender, body) {
      var c = document.getElementById('pp-chat-messages');
      var d = document.createElement('div');
      d.className = 'pp-msg pp-msg-' + (sender || 'system');
      d.textContent = body;
      c.appendChild(d);
      c.scrollTop = c.scrollHeight;
    }

    async send(body) {
      body = (body || '').trim();
      if (!body) return;
      await this.ensureToken();
      this.renderMsg('visitor', body); // optimistic — does NOT touch lastId (bug fix)
      try {
        if (this.cid === null) {
          var rs = await fetch(API + '/visitor/start', {
            method: 'POST', headers: { 'Content-Type': 'application/json' }, credentials: 'include',
            body: JSON.stringify({ visitor_token: this.token, page_url: location.href })
          });
          var ds = await rs.json();
          this.cid = ds.conversation_id; // may be null while backend is stubbed
        }
        await fetch(API + '/visitor/send', {
          method: 'POST', headers: { 'Content-Type': 'application/json' }, credentials: 'include',
          body: JSON.stringify({ visitor_token: this.token, conversation_id: this.cid, body: body })
        });
      } catch (e) { /* TODO: queue + retry with visible failure state */ }
    }
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', function () { new PPChat(); });
  } else {
    new PPChat();
  }
})();
EOF

cat > app/static/widget/widget.css << 'EOF'
#pp-chat-launcher{position:fixed;bottom:20px;right:20px;width:60px;height:60px;border-radius:50%;background:#0d9488;color:#fff;border:none;cursor:pointer;box-shadow:0 4px 12px rgba(0,0,0,.15);z-index:99999;display:flex;align-items:center;justify-content:center;transition:transform .2s ease}
#pp-chat-launcher:hover{transform:scale(1.05)}
#pp-chat-panel{position:fixed;bottom:90px;right:20px;width:370px;max-width:calc(100vw - 40px);height:500px;max-height:calc(100vh - 120px);background:#fff;border-radius:12px;box-shadow:0 8px 30px rgba(0,0,0,.12);z-index:99999;display:flex;flex-direction:column;overflow:hidden;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}
#pp-chat-panel[hidden]{display:none!important}
#pp-chat-panel header{padding:16px;background:#0d9488;color:#fff;display:flex;justify-content:space-between;align-items:center;font-weight:600}
#pp-chat-close{background:none;border:none;color:#fff;font-size:24px;cursor:pointer;padding:0;line-height:1}
#pp-chat-messages{flex:1;padding:16px;overflow-y:auto;display:flex;flex-direction:column;gap:8px}
.pp-msg{max-width:80%;padding:10px 14px;border-radius:18px;font-size:14px;line-height:1.4;word-wrap:break-word}
.pp-msg-visitor{align-self:flex-end;background:#0d9488;color:#fff;border-bottom-right-radius:4px}
.pp-msg-operator,.pp-msg-system,.pp-msg-ai{align-self:flex-start;background:#f3f4f6;color:#1f2937;border-bottom-left-radius:4px}
#pp-chat-form{padding:12px;border-top:1px solid #e5e7eb;display:flex;gap:8px}
#pp-chat-input{flex:1;padding:10px 14px;border:1px solid #d1d5db;border-radius:24px;outline:none;font-size:14px}
#pp-chat-input:focus{border-color:#0d9488}
#pp-chat-form button[type=submit]{background:#0d9488;color:#fff;border:none;border-radius:50%;width:40px;height:40px;cursor:pointer;display:flex;align-items:center;justify-content:center;font-size:16px}
@media(max-width:480px){#pp-chat-panel{bottom:0;right:0;left:0;width:100%;max-width:100%;height:100vh;max-height:100vh;border-radius:0}#pp-chat-launcher{bottom:16px;right:16px}}
EOF

cat > app/static/widget/demo.html << 'EOF'
<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Widget demo</title></head>
<body style="font-family:sans-serif;padding:40px">
<h1>ProxyPerk Chat — widget demo</h1>
<p>Single-tag embed below (CSS auto-injected by the loader). Backend endpoints are Phase-1 stubs.</p>
<script src="/static/widget/widget.js" data-api="/api/v1" data-site-key="demo"></script>
</body>
</html>
EOF

cat > tests/test_phase1.py << 'EOF'
from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)


def test_healthz_shape():
    r = client.get("/healthz")
    assert r.status_code == 200
    j = r.json()
    assert j["service"] == "proxyperk-chat"
    assert j["db"] in ("ok", "unavailable")


def test_handshake_token_and_cookie():
    r = client.post("/api/v1/visitor/handshake", json={"site_key": "test"})
    assert r.status_code == 200
    assert len(r.json()["visitor_token"]) >= 32
    assert "pp_visitor" in r.cookies


def test_send_accepts_null_conversation():
    r = client.post("/api/v1/visitor/send",
                    json={"visitor_token": "t", "conversation_id": None, "body": "hi"})
    assert r.status_code == 200
    assert r.json()["stub"] is True


def test_poll_stub_shape():
    r = client.get("/api/v1/visitor/poll?after_id=0")
    assert r.status_code == 200
    assert r.json()["messages"] == []


def test_auth_is_marked_stub():
    r = client.post("/api/v1/auth/login", json={"username": "a", "password": "b"})
    assert r.status_code == 200
    assert r.json()["stub"] is True


def test_widget_static_served():
    r = client.get("/static/widget/widget.js")
    assert r.status_code == 200
    assert "pp-chat-launcher" in r.text
    assert client.get("/static/widget/widget.css").status_code == 200
EOF

cat > README.md << 'EOF'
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
EOF

cat > deploy/systemd/chat-service.service << 'EOF'
# TEMPLATE - validate paths/user during Phase 6 deployment.
[Unit]
Description=ProxyPerk Chat (FastAPI/uvicorn)
After=network.target mariadb.service

[Service]
Type=exec
User=pydev
WorkingDirectory=/home/aikitpedia.com/chat_service
EnvironmentFile=/home/aikitpedia.com/chat_service/.env
ExecStart=/home/aikitpedia.com/chat_service/venv/bin/uvicorn app.main:app --host 127.0.0.1 --port 8000 --workers 2
Restart=always
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true

[Install]
WantedBy=multi-user.target
EOF

cat > deploy/cyberpanel/README.md << 'EOF'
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
EOF

cat > deploy/nginx/chat-service.conf << 'EOF'
# TEMPLATE - optional nginx variant (server itself uses OLS).
location /api/ {
    proxy_pass http://127.0.0.1:8000;
    proxy_http_version 1.1;
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_buffering off;          # SSE
    proxy_read_timeout 60s;       # long-poll holds up to 25s
}
location /static/widget/ { proxy_pass http://127.0.0.1:8000; }
location /healthz { proxy_pass http://127.0.0.1:8000; }
EOF

# Patch migration 001: required presence(last_seen) index + unique visits index
python3 - << 'PY'
import re
p = "migrations/versions/001_initial_models.py"
src = open(p).read()
changed = False
old = "op.create_index('idx_visits_date_token', 'visits', ['date', 'visitor_token'])"
if old in src:
    src = src.replace(old, "op.create_index('idx_visits_date_token', 'visits', ['date', 'visitor_token'], unique=True)")
    changed = True
anchor = "sa.PrimaryKeyConstraint('visitor_token'))"
if "idx_presence_last_seen" not in src and anchor in src:
    src = src.replace(anchor, anchor + "\n    op.create_index('idx_presence_last_seen', 'presence', ['last_seen'])", 1)
    changed = True
new = re.sub(r"op\.drop_index\([^)]*\);\s*", "", src)
if new != src:
    src = new; changed = True
if changed:
    open(p, "w").write(src); print("migration 001 patched")
else:
    print("migration 001 already correct - skipping")
PY

# ---- VERIFY on GitHub's runner: install, migrations up/down/up, tests ----
pip install -e ".[dev]"
alembic upgrade head
alembic downgrade base
alembic upgrade head
pytest tests/ -v

# ---- Only if everything passed: commit + push ----
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git add -A
if git diff --cached --quiet; then
  echo "DONE: tree already clean - nothing to push"
else
  git commit -m "fix: repair bootstrap defects; wire alembic; honest stub markers; migrations+tests verified in CI"
  git push origin HEAD:main
  echo "DONE: fixes pushed to main"
fi
