from fastapi.testclient import TestClient
from app.main import app
client = TestClient(app)
def test_healthz(): assert client.get("/healthz").status_code == 200
def test_handshake(): assert "visitor_token" in client.post("/api/v1/visitor/handshake", json={"site_key": "test"}).json()
