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
