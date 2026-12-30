from fastapi import APIRouter
from pydantic import BaseModel
router = APIRouter()
class LoginRequest(BaseModel): username: str; password: str
@router.post("/login")
def login(req: LoginRequest): return {"status": "ok", "session_token": "dummy-token"}
@router.post("/logout")
def logout(): return {"status": "logged_out"}
@router.get("/me")
def get_me(): return {"username": "admin", "role": "admin"}
