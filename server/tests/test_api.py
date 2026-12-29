import json
import os
import tempfile
import time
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
from api import Item, Session, app, engine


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
        body = {"assets": [key], "caption": "Hello", "when": time.time() + 200}
        assert c.post("/v1/schedules", json=body, headers=b).status_code == 404
        assert c.post("/v1/schedules", json=body, headers=a).status_code == 409
        assert c.delete("/v1/account", headers=a).is_success
        assert c.get("/v1/assets/" + key, headers=a).status_code == 401


def test_duplicate_task_cannot_claim_job_twice():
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


def headers(c, username):
    response = c.post(
        "/v1/register",
        json={"username": username, "password": "a correct test-only password"},
    )
    assert response.is_success, response.text
    return {"Authorization": "Bearer " + response.json()["token"]}


def jpeg():
    from io import BytesIO

    from PIL import Image

    buffer = BytesIO()
    Image.new("RGB", (32, 32)).save(buffer, "JPEG")
    return buffer.getvalue()


def send_photo(c, auth):
    response = c.post(
        "/v1/assets", files={"file": ("1.jpg", jpeg(), "image/jpeg")}, headers=auth
    )
    assert response.is_success, response.text
    return response.json()["id"]


def connect_fixture(auth, provider="1234"):
    from sqlalchemy import select

    from api import User, digest, engine, vault

    with Session(engine) as db:
        user = db.scalar(
            select(User).where(User.token == digest(auth["Authorization"][7:]))
        )
        owner = user.account_id
        generation = user.instagram_generation
        user.instagram = vault.encrypt(
            json.dumps([provider, "controlled-test-token"]).encode()
        ).decode()
        db.commit()
        return owner, generation


def test_failed_media_write_leaves_cleanup_record(monkeypatch):
    import api
    from worker import cleanup_media

    real_store = api.store
    keys = []

    def incomplete_store(key, body, mime):
        keys.append(key)
        real_store(key, body, mime)
        raise OSError("simulated store failure")

    with TestClient(app, raise_server_exceptions=False) as c:
        creator = headers(c, "store_failure")
        monkeypatch.setattr(api, "store", incomplete_store)
        response = c.post(
            "/v1/assets",
            files={"file": ("1.jpg", jpeg(), "image/jpeg")},
            headers=creator,
        )
        assert response.status_code == 500
        [key] = keys
        assert (root / key).is_file()
        assert c.get(f"/v1/assets/{key}", headers=creator).status_code == 404
        with Session(api.engine) as db:
            assert db.get(Item, key).state == "deleting"
            cleanup_media(db, time.time())
            assert db.get(Item, key) is None
        assert not (root / key).exists()


def test_delete_account_is_idempotent_and_retries_media_cleanup(monkeypatch):
    from worker import cleanup_media, discard

    with TestClient(app) as c:
        creator = headers(c, "cleanup_test")
        first, second = send_photo(c, creator), send_photo(c, creator)
        assert c.delete("/v1/account", headers=creator).is_success
        assert c.delete("/v1/account", headers=creator).is_success
        replacement = headers(c, "cleanup_test")
        assert c.get(f"/v1/assets/{first}", headers=replacement).status_code == 404
        assert c.get(f"/v1/assets/{second}", headers=creator).status_code == 401

    def one_failure(key):
        if key == second:
            raise OSError("simulated deletion failure")
        discard(key)

    with Session(engine) as db:
        monkeypatch.setattr("worker.discard", one_failure)
        cleanup_media(db, time.time())
        assert db.get(Item, first) is None
        assert db.get(Item, second).state == "deleting"
        assert (root / second).exists()
        monkeypatch.setattr("worker.discard", discard)
        cleanup_media(db, time.time() + 120)
        assert db.get(Item, second) is None
        assert not (root / second).exists()


def test_effect_result_cannot_attach_to_recreated_owner():
    import pytest
    from fastapi import HTTPException

    from api import User, save_asset

    with TestClient(app) as c, Session(engine, expire_on_commit=False) as db:
        creator = headers(c, "effect_deleted")
        former = db.get(User, "effect_deleted")
        owner = former.account_id
        db.expunge(former)
        assert c.delete("/v1/account", headers=creator).is_success
        headers(c, "effect_deleted")
        assert db.get(User, "effect_deleted").account_id != owner
        with pytest.raises(HTTPException, match="Log in again"):
            save_asset(db, former, jpeg(), "image/jpeg", job_key="retired")
        assert not db.query(Item).filter_by(owner=owner, kind="asset").count()


def test_oauth_callback_cannot_bind_after_account_replacement(monkeypatch):
    from types import SimpleNamespace
    from urllib.parse import parse_qs, urlparse

    import httpx

    monkeypatch.setenv("IG_CLIENT_ID", "fixture")
    monkeypatch.setenv("IG_CLIENT_SECRET", "fixture")
    monkeypatch.setenv("IG_CALLBACK", "https://fixture.test/callback")
    with TestClient(app, raise_server_exceptions=False) as c:
        creator = headers(c, "oauth_replaced")
        authorize = c.post("/v1/instagram", headers=creator)
        nonce = parse_qs(urlparse(authorize.json()["url"]).query)["state"][0]
        replacement = {}

        def token_response(*_args, **_kwargs):
            assert c.delete("/v1/account", headers=creator).is_success
            replacement.update(headers(c, "oauth_replaced"))
            return httpx.Response(
                200,
                json={"user_id": "owner", "access_token": "fixture"},
                request=httpx.Request("POST", "https://fixture.test/token"),
            )

        def exchange_response(*_args, **_kwargs):
            return httpx.Response(
                200,
                json={"access_token": "fixture"},
                request=httpx.Request("GET", "https://fixture.test/token"),
            )

        monkeypatch.setattr(
            "api.httpx",
            SimpleNamespace(
                post=token_response,
                get=exchange_response,
                HTTPError=httpx.HTTPError,
            ),
        )
        stale = c.get(
            "/v1/instagram/callback", params={"state": nonce, "code": "fixture"}
        )
        assert stale.status_code == 409
        assert c.get("/v1/instagram", headers=replacement).json() == {
            "connected": False,
            "schedule_idempotency": True,
            "connection_generation": None,
        }


def test_disconnect_serializes_with_publication_boundary():
    from worker import authorize_publish

    with TestClient(app) as c, Session(engine) as db:
        a, b = headers(c, "disconnect_early"), headers(c, "disconnect_later")
        owner, generation = connect_fixture(a)
        other_owner, other_generation = connect_fixture(b)
        first, second = (
            Item(owner=acct, kind="schedule", state="running", data={"generation": gen})
            for acct, gen in ((owner, generation), (other_owner, other_generation))
        )
        db.add_all([first, second])
        db.commit()
        first_id, second_id = first.id, second.id
        db.commit()
        assert c.delete("/v1/instagram", headers=a).is_success
        assert not authorize_publish(db, owner, first_id, generation, "old-container")
        assert db.get(Item, first_id).state == "cancelled"
        assert authorize_publish(
            db, other_owner, second_id, other_generation, "container"
        )
        assert c.delete("/v1/instagram", headers=b).status_code == 409
        assert c.delete("/v1/account", headers=b).status_code == 409


def test_schedule_retries_with_same_intent_and_rejects_changed_payload():
    with TestClient(app) as c:
        creator = headers(c, "schedule_retry")
        connect_fixture(creator)
        media = send_photo(c, creator)
        payload = {
            "assets": [media],
            "when": time.time() + 120,
            "caption": "My slides",
            "idempotency_key": "test_reused_intent",
        }
        first = c.post("/v1/schedules", json=payload, headers=creator)
        assert first.is_success, first.text
        assert (
            c.post("/v1/schedules", json=payload, headers=creator).json()
            == first.json()
        )
        payload["caption"] = "Different copy"
        assert c.post("/v1/schedules", json=payload, headers=creator).status_code == 409
        assert len(c.get("/v1/schedules", headers=creator).json()) == 1


def test_schedule_retry_cannot_move_to_a_reconnected_instagram_account():
    with TestClient(app) as c:
        creator = headers(c, "protected_schedule")
        connect_fixture(creator)
        generation = c.get("/v1/instagram", headers=creator).json()[
            "connection_generation"
        ]
        media = send_photo(c, creator)
        payload = {
            "assets": [media],
            "when": time.time() + 120,
            "caption": "Test schedule",
            "idempotency_key": "connected-intent",
            "connection_generation": generation,
        }
        assert (
            c.post("/v1/schedules", json=payload, headers=creator).json()["state"]
            == "queued"
        )
        assert c.delete("/v1/instagram", headers=creator).is_success
        connect_fixture(creator)
        assert (
            c.post("/v1/schedules", json=payload, headers=creator).json()["state"]
            == "cancelled"
        )
        payload["idempotency_key"] = "unsubmitted-intent"
        assert c.post("/v1/schedules", json=payload, headers=creator).status_code == 409
        assert len(c.get("/v1/schedules", headers=creator).json()) == 1


def test_dispatch_uses_recoverable_queue_specific_leases(tmp_path):
    from sqlalchemy import create_engine

    from api import upgrade_schema
    from worker import DISPATCH_LEASE, reconcile, reserve_dispatch

    isolated = create_engine(f"sqlite:///{tmp_path}/dispatch.db")
    upgrade_schema(isolated)
    with Session(isolated) as db:
        effect = Item(owner="fixture", kind="effect", state="queued", data={})
        schedule = Item(owner="fixture", kind="schedule", state="queued", data={})
        db.add_all([effect, schedule])
        db.commit()
        now = time.time()
        assert reserve_dispatch(db, "effect", now) == [effect.id]
        assert not reserve_dispatch(db, "effect", now)
        assert reserve_dispatch(db, "schedule", now) == [schedule.id]
        reconcile(db, now + DISPATCH_LEASE + 1)
        assert reserve_dispatch(db, "effect", now + DISPATCH_LEASE + 1) == [effect.id]


def test_cleanup_keeps_expired_assets_in_use_and_releases_terminal_ones():
    from worker import cleanup_media

    with TestClient(app) as c, Session(engine) as db:
        creator = headers(c, "asset_lease")
        media = send_photo(c, creator)
        image = db.get(Item, media)
        image.due = time.time() - 10
        job = Item(
            owner=image.owner, kind="effect", state="running", data={"asset": media}
        )
        db.add(job)
        db.commit()
        cleanup_media(db, time.time())
        assert (root / media).exists() and db.get(Item, media).state == "ready"
        job.state = "failed"
        db.commit()
        cleanup_media(db, time.time() + 601)
        assert not (root / media).exists() and db.get(Item, media) is None


def test_request_body_limits_apply_to_streamed_and_declared_lengths():
    with TestClient(app) as c:
        assert (
            c.post("/v1/register", content=b" " * (512 * 1024 + 1)).status_code == 413
        )

        def oversized():
            yield b" " * (300 * 1024)
            yield b" " * (300 * 1024)

        response = c.post(
            "/v1/register",
            content=oversized(),
            headers={"Content-Type": "application/json"},
        )
        assert response.status_code == 413


def test_mp4_probe_rejects_corrupt_input_and_accepts_real_clip(tmp_path):
    import shutil
    import subprocess

    import pytest

    if shutil.which("ffmpeg") is None or shutil.which("ffprobe") is None:
        pytest.skip("FFmpeg media validation tools unavailable")
    clip = tmp_path / "clip.mp4"
    subprocess.run(
        [
            "ffmpeg",
            "-v",
            "error",
            "-f",
            "lavfi",
            "-i",
            "color=s=16x16:d=0.2",
            "-c:v",
            "mpeg4",
            str(clip),
        ],
        check=True,
        timeout=10,
    )
    with TestClient(app) as c:
        creator = headers(c, "probe_video")
        bad = c.post(
            "/v1/assets",
            files={"file": ("bad.mp4", b"\x00\x00\x00\x18ftypmp42", "video/mp4")},
            headers=creator,
        )
        assert bad.status_code == 422
        with clip.open("rb") as content:
            good = c.post(
                "/v1/assets",
                files={"file": ("good.mp4", content, "video/mp4")},
                headers=creator,
            )
        assert good.is_success, good.text


def test_v010_sqlite_upgrade_keeps_users_and_rekeys_assets(tmp_path):
    from sqlalchemy import create_engine

    from api import User, upgrade_schema

    old = create_engine(f"sqlite:///{tmp_path}/old.db")
    with old.begin() as db:
        db.exec_driver_sql(
            "CREATE TABLE users (name VARCHAR PRIMARY KEY, password VARCHAR NOT NULL, "
            "token VARCHAR UNIQUE NOT NULL, expiry FLOAT NOT NULL, instagram VARCHAR)"
        )
        db.exec_driver_sql(
            "CREATE TABLE items (id VARCHAR PRIMARY KEY, owner VARCHAR NOT NULL, "
            "kind VARCHAR NOT NULL, state VARCHAR NOT NULL, data JSON NOT NULL, "
            "claimed_at FLOAT, due FLOAT NOT NULL)"
        )
        db.exec_driver_sql(
            "INSERT INTO users VALUES ('legacy', 'old-hash', 'old-token', 5000, NULL)"
        )
        db.exec_driver_sql(
            "INSERT INTO items VALUES ('media', 'legacy', 'asset', 'ready', '{}', NULL, 1000), "
            "('oauth', 'legacy', 'oauth', 'ready', '{}', NULL, 20), "
            "('post', 'legacy', 'schedule', 'queued', '{}', NULL, 100)"
        )
    upgrade_schema(old)
    upgrade_schema(old)
    with Session(old) as db:
        user = db.get(User, "legacy")
        assert user.token == "old-token"
        assert db.get(Item, "media").owner == user.account_id
        assert db.get(Item, "post").data["generation"] == user.instagram_generation
        assert db.get(Item, "oauth") is None


def test_image_edit_charges_only_once_per_approved_request(monkeypatch):
    from io import BytesIO

    from PIL import Image

    with TestClient(app) as c:
        owner = c.post(
            "/v1/register",
            json={"username": "image_editor", "password": "personal image edits fixture"},
        ).json()
        headers = {"Authorization": f"Bearer {owner['token']}"}
        monkeypatch.setenv("IMAGE_EDIT_OWNERS", owner["account_id"])
        monkeypatch.setenv("IMAGE_EDIT_DAILY_LIMIT", "1")

        def upload(color):
            content = BytesIO()
            Image.new("RGB", (96, 120), color).save(content, "PNG")
            return c.post(
                "/v1/assets",
                files={"file": ("input.png", content.getvalue(), "image/png")},
                headers=headers,
            ).json()["id"]

        body = {
            "asset": upload("red"),
            "mask": upload("white"),
            "prompt": "Replace the background with blue linen.",
            "idempotency_key": "confirmed-image-edit-1",
        }
        first = c.post("/v1/image-edits", json=body, headers=headers)
        assert first.status_code == 200
        assert c.post("/v1/image-edits", json=body, headers=headers).json() == first.json()
        assert (
            c.post(
                "/v1/image-edits", json={**body, "prompt": "Make it green"}, headers=headers
            ).status_code == 409
        )
        assert (
            c.post(
                "/v1/image-edits",
                json={**body, "idempotency_key": "confirmed-image-edit-2"},
                headers=headers,
            ).status_code == 429
        )


def test_worker_preserves_pixels_outside_the_edit_mask(monkeypatch):
    import base64
    from io import BytesIO

    import httpx
    from PIL import Image

    from worker import edit_photo

    def png(image):
        buffer = BytesIO()
        image.save(buffer, "PNG")
        return buffer.getvalue()

    calls = []

    def generate(url, *, headers, json, timeout):
        calls.append((url, headers, timeout))
        assert json["model"] == "gpt-image-2.6-flare"
        assert not json["store"]
        assert json["n"] == 1
        width, height = map(int, json["size"].split("x"))
        mask_data = base64.b64decode(json["mask"]["image_url"].split(",", 1)[1])
        with Image.open(BytesIO(mask_data)) as mask:
            assert mask.getpixel((width // 4, height // 2))[3] == 255
            assert mask.getpixel((3 * width // 4, height // 2))[3] == 0
        output = png(Image.new("RGB", (width, height), (0, 100, 255)))
        return httpx.Response(
            200,
            request=httpx.Request("POST", url),
            json={"data": [{"b64_json": base64.b64encode(output).decode()}]},
        )

    monkeypatch.setattr("worker.httpx.post", generate)
    source = Image.new("RGBA", (96, 120), (217, 83, 61, 140))
    editable = Image.new("L", source.size)
    editable.paste(255, (48, 0, 96, 120))
    generated = edit_photo(png(source), png(editable), "Replace the right half", "fixture")
    with Image.open(BytesIO(generated)) as result:
        assert result.size == source.size
        assert result.crop((0, 0, 48, 120)).tobytes() == source.crop((0, 0, 48, 120)).tobytes()
        assert result.getpixel((72, 60)) == (0, 100, 255, 255)
    assert len(calls) == 1
