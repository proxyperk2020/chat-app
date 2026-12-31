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
