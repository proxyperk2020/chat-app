from fastapi import APIRouter
from pydantic import BaseModel
import secrets
router = APIRouter()
class HandshakeRequest(BaseModel): site_key: str
class HandshakeResponse(BaseModel): visitor_token: str
@router.post("/handshake", response_model=HandshakeResponse)
def handshake(req: HandshakeRequest): return {"visitor_token": secrets.token_urlsafe(32)}
class StartRequest(BaseModel): visitor_token: str; name: str|None=None; email: str|None=None; page_url: str|None=None
@router.post("/start")
def start_conversation(req: StartRequest): return {"status": "started", "conversation_id": 1}
class SendRequest(BaseModel): visitor_token: str; conversation_id: int; body: str
@router.post("/send")
def send_message(req: SendRequest): return {"status": "sent"}
@router.get("/poll")
def poll(after_id: int = 0): return {"messages": []}
