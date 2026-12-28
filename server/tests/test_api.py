import os
import tempfile
from pathlib import Path

from cryptography.fernet import Fernet
from fastapi.testclient import TestClient

root = Path(tempfile.mkdtemp())
os.environ.update(
    DATABASE_URL=f"sqlite:///{root}/test.db",
    ENCRYPTION_KEY=Fernet.generate_key().decode(),
    LOCAL_STORE=str(root),
    ADMIN_TOKEN="only-in-test-suite",
)
from api import app


def test_template_requires_moderation_and_keeps_source_private():
    with TestClient(app) as c:

        def register(name):
            token = c.post(
                "/v1/register",
                json={"username": name, "password": "correct paper pencil 501!"},
            ).json()["token"]
            return {"Authorization": f"Bearer {token}"}

        creator, admin = (
            register("artist"),
            {"Authorization": "Bearer only-in-test-suite"},
        )
        template = {
            "name": "Summer",
            "slides": 2,
            "ratio": "4:5",
            "layers": [{"kind": "slot", "x": 0, "y": 0, "w": 900, "h": 900}],
        }
        item = c.post("/v1/templates", json=template, headers=creator).json()
        assert c.get("/v1/templates").json() == []
        url = "/v1/templates/" + item["id"] + "/approve"
        assert c.post(url, headers=creator).status_code == 403
        assert c.post(url, headers=admin).is_success
        assert c.get("/v1/templates").json()[0]["design"] == template
        template["layers"][0]["path"] = "/private/DCIM/file"
        assert (
            c.post("/v1/templates", json=template, headers=creator).status_code == 422
        )


def test_private_assets_and_scheduling():
    from io import BytesIO

    from PIL import Image

    img = BytesIO()
    Image.new("RGB", (128, 128), "red").save(img, format="JPEG")
    with TestClient(app) as c:

        def register(name):
            token = c.post(
                "/v1/register",
                json={"username": name, "password": "do not reuse test password"},
            ).json()["token"]
            return {"Authorization": "Bearer " + token}

        a, b = register("first"), register("second")
        media = c.post(
            "/v1/assets",
            files={"file": ("1.jpg", img.getvalue(), "image/jpeg")},
            headers=a,
        )
        assert media.status_code == 200
        key = media.json()["id"]
        assert c.get("/v1/assets/" + key, headers=b).status_code == 404
        assert c.get("/v1/assets/" + key, headers=a).status_code == 200
        import time

        body = {"assets": [key], "caption": "Hello", "when": time.time() + 200}
        assert c.post("/v1/schedules", json=body, headers=b).status_code == 404
        assert c.post("/v1/schedules", json=body, headers=a).status_code == 409
        assert c.delete("/v1/account", headers=a).is_success
        assert c.get("/v1/assets/" + key, headers=a).status_code == 401


def test_duplicate_task_cannot_claim_job_twice():
    import time

    from api import Item, Session, engine
    from worker import claim

    with TestClient(app), Session(engine) as db:
        job = Item(
            owner="artist",
            kind="schedule",
            state="queued",
            data={},
            due=time.time() - 1,
        )
        db.add(job)
        db.commit()
        key = job.id
        assert claim(db, key)
        assert not claim(db, key)


def test_interrupted_publish_requires_manual_verification():
    from api import Item, Session, engine
    from worker import claim, reconcile

    with TestClient(app), Session(engine) as db:
        job = Item(
            owner="artist",
            kind="schedule",
            data={"container": "test"},
            state="publishing",
            claimed_at=1,
            due=1,
        )
        db.add(job)
        db.commit()
        reconcile(db, 8000)
        assert job.state == "verify"
        assert not claim(db, job.id)
