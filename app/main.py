from fastapi import FastAPI
from fastapi.staticfiles import StaticFiles
from app.api.v1 import visitor, auth, stream
from app.core.config import settings

app = FastAPI(title="ProxyPerk Chat", version="0.2.0")
app.include_router(visitor.router, prefix="/api/v1/visitor", tags=["Visitor"])
app.include_router(auth.router, prefix="/api/v1/auth", tags=["Auth"])
app.include_router(stream.router, prefix="/api/v1", tags=["Stream"])
app.mount("/static/widget", StaticFiles(directory="app/static/widget"), name="widget")

@app.get("/healthz")
def health_check():
    return {"status": "ok", "service": "proxyperk-chat"}
