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
