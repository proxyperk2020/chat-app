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
