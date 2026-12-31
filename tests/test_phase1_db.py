import re, time
from fastapi.testclient import TestClient
from app.core.config import settings
from app.core.database import SessionLocal
from app.core.security import hash_password
from app.models import Conversation, Message, Operator

def make_operator(username="op1", password="secret123", role="operator", active=True):
    db = SessionLocal()
    op = Operator(username=username, password_hash=hash_password(password), role=role, display_name=username, active=active)
    db.add(op); db.commit(); db.refresh(op); db.close()
    return op.id

def login(client, username="op1", password="secret123"):
    r = client.post("/api/v1/auth/login", json={"username": username, "password": password})
    assert r.status_code == 200, r.text
    return r.json()["csrf_token"]

def start_convo(client):
    r = client.post("/api/v1/visitor/handshake", json={"site_key": "test"})
    token = r.json()["visitor_token"]
    r = client.post("/api/v1/visitor/start", json={"visitor_token": token, "page_url": "https://example.com"})
    assert r.status_code == 200, r.text
    return token, r.json()["conversation_id"]

def test_start_creates_and_resumes(client):
    token, cid = start_convo(client)
    r = client.post("/api/v1/visitor/start", json={"visitor_token": token})
    assert r.json()["conversation_id"] == cid and r.json()["resumed"] is True

def test_send_persists_and_bumps_unread(client):
    token, cid = start_convo(client)
    r = client.post("/api/v1/visitor/send", json={"visitor_token": token, "conversation_id": cid, "body": "hello"})
    assert r.status_code == 200
    db = SessionLocal()
    m = db.get(Message, r.json()["id"])
    c = db.get(Conversation, cid)
    assert m.body == "hello" and m.sender == "visitor" and c.unread_operator == 1
    db.close()

def test_send_wrong_token_rejected(client):
    token, cid = start_convo(client)
    r = client.post("/api/v1/visitor/send", json={"visitor_token": "someone-else", "conversation_id": cid, "body": "x"})
    assert r.status_code == 404

def test_poll_returns_new_messages(client):
    token, cid = start_convo(client)
    client.post("/api/v1/visitor/send", json={"visitor_token": token, "conversation_id": cid, "body": "ping"})
    r = client.get(f"/api/v1/visitor/poll?after_id=0&token={token}")
    assert r.status_code == 200 and any(m["body"] == "ping" for m in r.json()["messages"])

def test_poll_timeout_empty(client, monkeypatch):
    monkeypatch.setattr(settings, "POLL_MAX_SECONDS", 1)
    token, cid = start_convo(client)
    t0 = time.monotonic()
    r = client.get(f"/api/v1/visitor/poll?after_id=0&token={token}")
    assert r.json()["messages"] == [] and time.monotonic() - t0 >= 1

def test_history_pagination(client, monkeypatch):
    monkeypatch.setattr(settings, "SEND_RATE_PER_MIN", 1000)
    token, cid = start_convo(client)
    for i in range(35): client.post("/api/v1/visitor/send", json={"visitor_token": token, "conversation_id": cid, "body": f"m{i}"})
    r = client.post("/api/v1/visitor/history", json={"visitor_token": token})
    j = r.json()
    assert len(j["messages"]) == 30 and j["has_more"] is True
    r2 = client.post("/api/v1/visitor/history", json={"visitor_token": token, "before_id": j["messages"][0]["id"]})
    assert len(r2.json()["messages"]) == 5 and r2.json()["has_more"] is False

def test_identity_saves_fields(client):
    token, cid = start_convo(client)
    r = client.post("/api/v1/visitor/identity", json={"visitor_token": token, "name": "Rahim", "email": "r@example.com"})
    assert r.status_code == 200
    db = SessionLocal()
    c = db.get(Conversation, cid)
    assert c.name == "Rahim" and c.email == "r@example.com"
    db.close()

def test_presence_throttle_and_left_final(client):
    token, cid = start_convo(client)
    r = client.post("/api/v1/visitor/presence", json={"visitor_token": token, "state": "visible"})
    assert r.json().get("throttled") is True
    client.post("/api/v1/visitor/presence", json={"visitor_token": token, "state": "left"})
    r = client.post("/api/v1/visitor/presence", json={"visitor_token": token, "state": "hidden"})
    assert r.json().get("final") is True

def test_verify_flow(client, monkeypatch):
    sent = {}
    monkeypatch.setattr("app.api.v1.visitor.send_email", lambda to, subject, body: sent.update(to=to, body=body))
    token, cid = start_convo(client)
    r = client.post("/api/v1/visitor/verify/request", json={"email": "r@example.com"})
    assert r.status_code == 200 and r.json()["sent"] is True
    code = re.search(r"(\d{6})", sent["body"]).group(1)
    bad = client.post("/api/v1/visitor/verify/confirm", json={"visitor_token": token, "email": "r@example.com", "code": "000000"})
    assert bad.status_code == 400
    ok = client.post("/api/v1/visitor/verify/confirm", json={"visitor_token": token, "email": "r@example.com", "code": code})
    assert ok.status_code == 200 and ok.json()["verified"] is True

def test_upload_png_ok_and_fake_rejected(client):
    token, cid = start_convo(client)
    png = b"\x89PNG\r\n\x1a\n" + b"0" * 100
    r = client.post("/api/v1/visitor/upload", files={"file": ("x.png", png, "image/png")}, data={"visitor_token": token, "conversation_id": str(cid)})
    assert r.status_code == 200, r.text
    name = r.json()["attachment_path"]
    assert re.match(r"^[a-f0-9]{32}\.png$", name)
    f = client.get(f"/api/v1/visitor/file/{name}")
    assert f.status_code == 200 and f.headers["content-type"] == "image/png"
    bad = client.post("/api/v1/visitor/upload", files={"file": ("evil.png", b"not an image at all", "image/png")}, data={"visitor_token": token, "conversation_id": str(cid)})
    assert bad.status_code == 415

def test_file_access_control(client):
    token, cid = start_convo(client)
    png = b"\x89PNG\r\n\x1a\n" + b"0" * 50
    r = client.post("/api/v1/visitor/upload", files={"file": ("x.png", png, "image/png")}, data={"visitor_token": token, "conversation_id": str(cid)})
    name = r.json()["attachment_path"]
    other = client.get(f"/api/v1/visitor/file/{name}?token=not-the-owner")
    assert other.status_code == 403

def test_login_success_and_me(client):
    make_operator(); login(client)
    r = client.get("/api/v1/auth/me")
    assert r.status_code == 200 and r.json()["username"] == "op1"

def test_login_wrong_password_401(client):
    make_operator()
    r = client.post("/api/v1/auth/login", json={"username": "op1", "password": "wrong"})
    assert r.status_code == 401

def test_login_rate_limit_429(client):
    make_operator()
    for _ in range(5): client.post("/api/v1/auth/login", json={"username": "op1", "password": "wrong"})
    r = client.post("/api/v1/auth/login", json={"username": "op1", "password": "secret123"})
    assert r.status_code == 429

def test_login_inactive_403(client):
    make_operator(username="off", active=False)
    r = client.post("/api/v1/auth/login", json={"username": "off", "password": "secret123"})
    assert r.status_code == 403

def test_logout_revokes(client):
    make_operator()
    csrf = login(client)
    r = client.post("/api/v1/auth/logout", headers={"X-CSRF-Token": csrf})
    assert r.status_code == 200 and client.get("/api/v1/auth/me").status_code == 401

def test_logout_all_revokes_other_sessions(client):
    make_operator()
    from app.main import app
    csrf = login(client)
    with TestClient(app) as second:
        login(second)
        assert second.get("/api/v1/auth/me").status_code == 200
        r = client.post("/api/v1/auth/logout-all", headers={"X-CSRF-Token": csrf})
        assert r.status_code == 200 and second.get("/api/v1/auth/me").status_code == 401

def test_csrf_required_on_mutations(client):
    make_operator()
    login(client)
    token, cid = start_convo(client)
    r = client.post("/api/v1/operator/claim", json={"conversation_id": cid})
    assert r.status_code == 403

def test_operator_sees_visitor_message_dod(client):
    token, cid = start_convo(client)
    client.post("/api/v1/visitor/send", json={"visitor_token": token, "conversation_id": cid, "body": "help me"})
    make_operator()
    login(client)
    chats = client.get("/api/v1/operator/chats").json()["chats"]
    assert any(c["id"] == cid and c["last_message"] == "help me" for c in chats)
    thread = client.get(f"/api/v1/operator/thread/{cid}").json()
    assert any(m["body"] == "help me" and m["sender"] == "visitor" for m in thread["messages"])

def test_claim_conflict_409(client):
    make_operator("op1"); make_operator("op2")
    token, cid = start_convo(client)
    csrf1 = login(client, "op1")
    r = client.post("/api/v1/operator/claim", json={"conversation_id": cid}, headers={"X-CSRF-Token": csrf1})
    assert r.status_code == 200
    from app.main import app
    with TestClient(app) as second:
        csrf2 = login(second, "op2")
        r2 = second.post("/api/v1/operator/claim", json={"conversation_id": cid}, headers={"X-CSRF-Token": csrf2})
        assert r2.status_code == 409

def test_reply_non_owner_409_then_owner_ok(client):
    make_operator()
    token, cid = start_convo(client)
    csrf = login(client)
    r = client.post("/api/v1/operator/reply", json={"conversation_id": cid, "body": "hi"}, headers={"X-CSRF-Token": csrf})
    assert r.status_code == 409
    client.post("/api/v1/operator/claim", json={"conversation_id": cid}, headers={"X-CSRF-Token": csrf})
    r2 = client.post("/api/v1/operator/reply", json={"conversation_id": cid, "body": "hi there"}, headers={"X-CSRF-Token": csrf})
    assert r2.status_code == 200
    db = SessionLocal()
    c = db.get(Conversation, cid)
    assert c.unread_visitor == 1
    db.close()

def test_send_rate_limit(client, monkeypatch):
    monkeypatch.setattr(settings, "SEND_RATE_PER_MIN", 2)
    token, cid = start_convo(client)
    for i in range(2): client.post("/api/v1/visitor/send", json={"visitor_token": token, "conversation_id": cid, "body": f"m{i}"})
    r = client.post("/api/v1/visitor/send", json={"visitor_token": token, "conversation_id": cid, "body": "m3"})
    assert r.status_code == 429
