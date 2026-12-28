import hashlib
import json
import os
import secrets
import time
import uuid
from contextlib import asynccontextmanager
from io import BytesIO
from pathlib import Path
from typing import Literal
from urllib.parse import urlencode

import boto3
import httpx
from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError
from botocore.config import Config
from cryptography.fernet import Fernet
from fastapi import Depends, FastAPI, Header, HTTPException, Response, UploadFile
from PIL import Image, UnidentifiedImageError
from pydantic import BaseModel, Field
from sqlalchemy import JSON, Float, String, create_engine, delete, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import DeclarativeBase, Mapped, Session, mapped_column

env = os.environ
engine = create_engine(env["DATABASE_URL"], pool_pre_ping=True)
vault = Fernet(env["ENCRYPTION_KEY"])
hasher = PasswordHasher()


def uid():
    return uuid.uuid4().hex


class Base(DeclarativeBase):
    pass


class User(Base):
    __tablename__ = "users"
    name: Mapped[str] = mapped_column(String, primary_key=True)
    password: Mapped[str]
    token: Mapped[str] = mapped_column(unique=True)
    expiry: Mapped[float]
    instagram: Mapped[str | None]


class Item(Base):
    __tablename__ = "items"
    id: Mapped[str] = mapped_column(primary_key=True, default=uid)
    owner: Mapped[str] = mapped_column(index=True)
    kind: Mapped[str] = mapped_column(index=True)
    state: Mapped[str] = mapped_column(index=True)
    data: Mapped[dict] = mapped_column(JSON)
    claimed_at: Mapped[float | None]
    due: Mapped[float] = mapped_column(Float, default=time.time)


@asynccontextmanager
async def lifespan(app):
    Base.metadata.create_all(engine)
    yield


app = FastAPI(lifespan=lifespan)


@app.get("/v1/source")
def source():
    return {"license": "AGPL-3.0-only", "url": env.get("SOURCE_URL", "")}


def db_session():
    with Session(engine, expire_on_commit=False) as db:
        yield db


DB = Depends(db_session)


def digest(s):
    return hashlib.sha256(s.encode()).hexdigest()


def auth(authorization: str = Header(""), db: Session = DB):
    user = db.scalar(
        select(User).where(
            User.token == digest(authorization.removeprefix("Bearer ")),
            User.expiry > time.time(),
        )
    )
    if not user:
        raise HTTPException(401, "Log in again")
    return user


AUTH = Depends(auth)


class Account(BaseModel):
    username: str = Field(pattern=r"^[a-z0-9_]{3,32}$")
    password: str = Field(min_length=12, max_length=128)


def issue(user, db):
    token = secrets.token_urlsafe(40)
    user.token = digest(token)
    user.expiry = time.time() + 86400 * 30
    db.add(user)
    try:
        db.commit()
    except IntegrityError:
        raise HTTPException(409, "Name unavailable")
    return {"token": token}


@app.post("/v1/register")
def register(body: Account, db: Session = DB):
    return issue(User(name=body.username, password=hasher.hash(body.password)), db)


@app.post("/v1/login")
def login(body: Account, db: Session = DB):
    user = db.get(User, body.username)
    try:
        if user and hasher.verify(user.password, body.password):
            return issue(user, db)
    except VerifyMismatchError:
        pass
    raise HTTPException(401, "Invalid credentials")


@app.post("/v1/logout")
def logout(user: User = AUTH, db: Session = DB):
    user.expiry = 0
    db.commit()


def insert(db, user, kind, state, data, due=None):
    entry = Item(
        owner=user.name, kind=kind, state=state, data=data, due=due or time.time()
    )
    db.add(entry)
    db.commit()
    return {"id": entry.id, "state": state}


def owned(db, user, key, kind):
    entry = db.get(Item, key)
    if not entry or entry.owner != user.name or entry.kind != kind:
        raise HTTPException(404, "Not found")
    return entry


def moderate(authorization: str = Header("")):
    if not env.get("ADMIN_TOKEN") or not secrets.compare_digest(
        authorization, "Bearer " + env["ADMIN_TOKEN"]
    ):
        raise HTTPException(403)


@app.get("/v1/templates")
def designs(db: Session = DB):
    return [
        {"id": e.id, "design": e.data}
        for e in db.scalars(
            select(Item)
            .filter_by(kind="template", state="approved")
            .order_by(Item.due.desc())
            .limit(250)
        )
    ]


@app.get("/v1/moderation", dependencies=[Depends(moderate)])
def queue(db: Session = DB):
    return [
        {"id": e.id, "design": e.data}
        for e in db.scalars(
            select(Item).filter_by(kind="template", state="pending").limit(100)
        )
    ]


@app.post("/v1/templates/{key}/{action}", dependencies=[Depends(moderate)])
def approve(key: str, action: str, db: Session = DB):
    e = db.get(Item, key)
    if not e or e.kind != "template" or action not in ("approve", "reject"):
        raise HTTPException(404)
    e.state = "approved" if action == "approve" else "rejected"
    db.commit()


@app.post("/v1/templates")
def submit(body: dict, user: User = AUTH, db: Session = DB):
    allowed = {
        "kind",
        "x",
        "y",
        "w",
        "h",
        "angle",
        "color",
        "radius",
        "shape",
        "text",
        "font",
        "opacity",
    }

    def valid(layer):
        return (
            isinstance(layer, dict)
            and not set(layer) - allowed
            and layer.get("kind") in ("slot", "text", "sticker")
            and all(type(layer.get(k)) in (float, int) for k in ("x", "y", "w", "h"))
            and all(
                isinstance(v, str) and len(v) <= 120
                if k in ("kind", "text", "font", "shape")
                else type(v) in (float, int) and abs(v) <= 0xFFFFFFFF
                for k, v in layer.items()
            )
            and all(0 < layer[k] <= 21600 for k in ("w", "h"))
            and abs(layer["x"]) <= 21600
            and abs(layer["y"]) <= 21600
            and 0 <= layer.get("opacity", 1) <= 1
        )

    if not (
        set(body) - {"bg", "end"} == {"name", "slides", "ratio", "layers"}
        and all(
            type(body.get(key, 0)) is int and 0 <= body.get(key, 0) <= 0xFFFFFFFF
            for key in ("bg", "end")
        )
        and isinstance(body["name"], str)
        and 0 < len(body["name"]) <= 70
        and type(body["slides"]) == int
        and 1 <= body["slides"] <= 20
        and body["ratio"] in ("1:1", "4:5", "3:4", "9:16", "16:9")
        and isinstance(body["layers"], list)
        and 1 <= len(body["layers"]) <= 100
        and all(map(valid, body["layers"]))
    ):
        raise HTTPException(422, "Invalid template")
    return insert(db, user, "template", "pending", body)


def bucket():
    return boto3.client(
        "s3",
        endpoint_url=env["S3_ENDPOINT"],
        config=Config(signature_version="s3v4", s3={"addressing_style": "path"}),
    )


def store(key, body, mime):
    if env.get("LOCAL_STORE"):
        (Path(env["LOCAL_STORE"]) / key).write_bytes(body)
    else:
        bucket().put_object(
            Bucket=env["S3_BUCKET"], Key=key, Body=body, ContentType=mime
        )


def load(key):
    if env.get("LOCAL_STORE"):
        return (Path(env["LOCAL_STORE"]) / key).read_bytes()
    return bucket().get_object(Bucket=env["S3_BUCKET"], Key=key)["Body"].read()


def discard(key):
    if env.get("LOCAL_STORE"):
        (Path(env["LOCAL_STORE"]) / key).unlink(missing_ok=True)
    else:
        bucket().delete_object(Bucket=env["S3_BUCKET"], Key=key)


def save_asset(db, user, data, mime):
    item = Item(
        id=uid(),
        owner=user.name,
        kind="asset",
        state="ready",
        data={"mime": mime},
        due=time.time() + 86400,
    )
    store(item.id, data, mime)
    db.add(item)
    db.commit()
    return {"id": item.id}


@app.post("/v1/assets")
def upload(file: UploadFile, user: User = AUTH, db: Session = DB):
    data = file.file.read(100_000_001)
    if len(data) > 100_000_000:
        raise HTTPException(413)
    if data[4:8] == b"ftyp" and file.content_type == "video/mp4":
        mime = "video/mp4"
    else:
        try:
            with Image.open(BytesIO(data)) as img:
                if (
                    img.format not in ("JPEG", "PNG")
                    or img.width * img.height > 25000000
                ):
                    raise HTTPException(422)
                mime = Image.MIME[img.format]
                img.verify()
        except (
            UnidentifiedImageError,
            OSError,
            Image.DecompressionBombError,
            ValueError,
        ):
            raise HTTPException(422)
    return save_asset(db, user, data, mime)


@app.get("/v1/assets/{key}")
def read_asset(key: str, user: User = AUTH, db: Session = DB):
    item = owned(db, user, key, "asset")
    return Response(
        load(key), media_type=item.data["mime"], headers={"Cache-Control": "no-store"}
    )


@app.delete("/v1/account")
def remove(user: User = AUTH, db: Session = DB):
    for e in db.scalars(select(Item).filter_by(owner=user.name)):
        if e.kind == "asset":
            discard(e.id)
        db.delete(e)
    db.delete(user)
    db.commit()


@app.get("/v1/instagram")
def connected(user: User = AUTH):
    return {"connected": bool(user.instagram)}


@app.post("/v1/instagram")
def connect(user: User = AUTH, db: Session = DB):
    if not env.get("IG_CLIENT_ID"):
        raise HTTPException(503, "Instagram disabled on this server")
    nonce = insert(db, user, "oauth", "ready", {}, time.time() + 600)["id"]
    params = {
        "client_id": env["IG_CLIENT_ID"],
        "redirect_uri": env["IG_CALLBACK"],
        "response_type": "code",
        "scope": "instagram_business_basic,instagram_business_content_publish",
        "state": nonce,
    }
    return {"url": "https://www.instagram.com/oauth/authorize?" + urlencode(params)}


@app.get("/v1/instagram/callback")
def oauth(state: str, code: str, db: Session = DB):
    owner = db.scalar(
        delete(Item)
        .where(Item.id == state, Item.kind == "oauth", Item.due > time.time())
        .returning(Item.owner)
    )
    if not owner:
        raise HTTPException(400)
    db.commit()
    secret = env["IG_CLIENT_SECRET"]
    r = httpx.post(
        "https://api.instagram.com/oauth/access_token",
        data={
            "client_id": env["IG_CLIENT_ID"],
            "client_secret": secret,
            "grant_type": "authorization_code",
            "redirect_uri": env["IG_CALLBACK"],
            "code": code,
        },
    )
    if r.is_error:
        raise HTTPException(400, "Authorization failed")
    info = r.json()
    if "data" in info:
        info = info["data"][0]
    long = httpx.get(
        "https://graph.instagram.com/access_token",
        params={
            "grant_type": "ig_exchange_token",
            "client_secret": secret,
            "access_token": info["access_token"],
        },
    )
    if long.is_error:
        raise HTTPException(400, "Token exchange failed")
    user = db.get(User, owner)
    user.instagram = vault.encrypt(
        json.dumps([str(info["user_id"]), long.json()["access_token"]]).encode()
    ).decode()
    db.commit()
    return "Connected. Return to FlowFrame."


@app.delete("/v1/instagram")
def disconnect(user: User = AUTH, db: Session = DB):
    user.instagram = None
    db.execute(
        update(Item)
        .filter_by(owner=user.name, kind="schedule", state="queued")
        .values(state="cancelled")
    )
    db.commit()


class Schedule(BaseModel):
    assets: list[str] = Field(min_length=1, max_length=20)
    when: float
    caption: str = Field(max_length=2200)


@app.post("/v1/schedules")
def schedule(req: Schedule, user: User = AUTH, db: Session = DB):
    if not time.time() < req.when < time.time() + 86400 * 30:
        raise HTTPException(422, "Choose a time within 30 days")
    for key in req.assets:
        item = owned(db, user, key, "asset")
        if item.data["mime"] == "image/png":
            raise HTTPException(422, "Use JPEG for Instagram")
        item.due = max(item.due, req.when + 86400)
    if not user.instagram:
        raise HTTPException(409, "Connect Instagram first")
    body = req.model_dump()
    body["account"] = json.loads(vault.decrypt(user.instagram.encode()))[0]
    return insert(db, user, "schedule", "queued", body, req.when)


@app.get("/v1/schedules")
def schedules(user: User = AUTH, db: Session = DB):
    return [
        {"id": i.id, "state": i.state, "when": i.due, "caption": i.data["caption"]}
        for i in db.scalars(
            select(Item)
            .filter_by(owner=user.name, kind="schedule")
            .order_by(Item.due.desc())
            .limit(100)
        )
    ]


@app.delete("/v1/schedules/{key}")
def cancel(key: str, user: User = AUTH, db: Session = DB):
    job = owned(db, user, key, "schedule")
    if not db.execute(
        update(Item).filter_by(id=job.id, state="queued").values(state="cancelled")
    ).rowcount:
        raise HTTPException(409)
    db.commit()


class Effect(BaseModel):
    asset: str
    effect: Literal["film", "sunset", "hair"]


@app.post("/v1/effects/jobs")
def request_effect(req: Effect, user: User = AUTH, db: Session = DB):
    if env.get("ENABLE_AI") != "1":
        raise HTTPException(503, "AI worker disabled")
    if not owned(db, user, req.asset, "asset").data["mime"].startswith("image/"):
        raise HTTPException(422)
    return insert(db, user, "effect", "queued", req.model_dump())


@app.get("/v1/effects/jobs/{key}")
def status(key: str, user: User = AUTH, db: Session = DB):
    job = owned(db, user, key, "effect")
    return {"state": job.state, "result": job.data.get("result")}
