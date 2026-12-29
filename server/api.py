import hashlib
import json
import math
import os
import secrets
import shutil
import subprocess
import tempfile
import time
import uuid
from contextlib import asynccontextmanager
from pathlib import Path
from typing import BinaryIO, Literal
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
from sqlalchemy import (
    JSON,
    Float,
    Index,
    String,
    create_engine,
    delete,
    func,
    inspect,
    select,
    text,
    update,
)
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import DeclarativeBase, Mapped, Session, mapped_column
from starlette.responses import JSONResponse

env = os.environ
engine = create_engine(env["DATABASE_URL"], pool_pre_ping=True)
vault = Fernet(env["ENCRYPTION_KEY"])
hasher = PasswordHasher()
DAY = 86_400
ASSET_BYTES = 100_000_000
MAX_ASSETS = 150
ACCOUNT_ASSET_BYTES = 1_000_000_000
ASSET_WRITE_LEASE = 300
ACTIVE_JOBS = ("queued", "dispatched", "running", "publishing")
REVOCABLE_JOBS = ("queued", "dispatched", "running")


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
    account_id: Mapped[str] = mapped_column(default=uid)
    instagram_generation: Mapped[str] = mapped_column(default=uid)

    __table_args__ = (Index("ix_users_account_id", "account_id", unique=True),)


class AccountDeletion(Base):
    __tablename__ = "account_deletions"
    account_id: Mapped[str] = mapped_column(primary_key=True)
    token: Mapped[str] = mapped_column(index=True)
    expires: Mapped[float]


class Item(Base):
    __tablename__ = "items"
    id: Mapped[str] = mapped_column(primary_key=True, default=uid)
    owner: Mapped[str] = mapped_column(index=True)
    kind: Mapped[str] = mapped_column(index=True)
    state: Mapped[str] = mapped_column(index=True)
    data: Mapped[dict] = mapped_column(JSON)
    claimed_at: Mapped[float | None]
    due: Mapped[float] = mapped_column(Float, default=time.time)
    size_bytes: Mapped[int | None]
    request_key: Mapped[str | None]

    __table_args__ = (
        Index("ix_items_request_key", "owner", "kind", "request_key", unique=True),
    )


def upgrade_schema(database):
    """Add lifecycle columns and rekey owner references in one transaction."""
    with database.begin() as conn:
        if conn.dialect.name == "postgresql":
            # Exclude a concurrent startup running the same migration.
            conn.execute(text("SELECT pg_advisory_xact_lock(1762489311)"))
        elif conn.dialect.name == "sqlite":
            conn.exec_driver_sql("BEGIN IMMEDIATE")
        Base.metadata.create_all(conn)
        users = {column["name"] for column in inspect(conn).get_columns("users")}
        items = {column["name"] for column in inspect(conn).get_columns("items")}
        migrating_owners = "account_id" not in users
        if migrating_owners:
            conn.exec_driver_sql("ALTER TABLE users ADD COLUMN account_id VARCHAR")
            conn.exec_driver_sql(
                "ALTER TABLE users ADD COLUMN instagram_generation VARCHAR"
            )
        if "size_bytes" not in items:
            conn.exec_driver_sql("ALTER TABLE items ADD COLUMN size_bytes INTEGER")
        if "request_key" not in items:
            conn.exec_driver_sql("ALTER TABLE items ADD COLUMN request_key VARCHAR")
        if migrating_owners:
            for name in conn.scalars(select(User.name)).all():
                account, generation = uid(), uid()
                conn.execute(
                    update(User)
                    .where(User.name == name)
                    .values(account_id=account, instagram_generation=generation)
                )
                conn.execute(
                    update(Item).where(Item.owner == name).values(owner=account)
                )
                # Outstanding legacy OAuth states have no generation binding.
                conn.execute(
                    delete(Item).where(Item.owner == account, Item.kind == "oauth")
                )
                for key, data in conn.execute(
                    select(Item.id, Item.data).where(
                        Item.owner == account,
                        Item.kind == "schedule",
                        Item.state == "queued",
                    )
                ).all():
                    conn.execute(
                        update(Item)
                        .where(Item.id == key)
                        .values(data={**data, "generation": generation})
                    )
            orphan = Item.owner.not_in(select(User.account_id))
            conn.execute(
                update(Item)
                .where(orphan, Item.kind == "asset")
                .values(state="deleting")
            )
            conn.execute(delete(Item).where(orphan, Item.kind != "asset"))
            conn.execute(
                update(Item).where(Item.state == "running").values(state="failed")
            )
            conn.execute(
                update(Item).where(Item.state == "publishing").values(state="verify")
            )
            if conn.dialect.name == "postgresql":
                conn.exec_driver_sql(
                    "ALTER TABLE users ALTER COLUMN account_id SET NOT NULL"
                )
                conn.exec_driver_sql(
                    "ALTER TABLE users ALTER COLUMN instagram_generation SET NOT NULL"
                )
        for table in (User.__table__, Item.__table__):
            for index in table.indexes:
                index.create(conn, checkfirst=True)


class BodyLimits:
    """Count request bytes before multipart parsing can retain the body."""

    def __init__(self, app):
        self.app = app
        self.uploads_in_progress = 0

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return
        upload = scope["method"] == "POST" and scope["path"] == "/v1/assets"
        limit = ASSET_BYTES + 65_536 if upload else 512 * 1024
        declared = dict(scope["headers"]).get(b"content-length", b"")
        if declared and (
            not declared.isdigit() or len(declared) > 12 or int(declared) > limit
        ):
            await JSONResponse({"detail": "Request is too large"}, status_code=413)(
                scope, receive, send
            )
            return
        if upload and self.uploads_in_progress >= 4:
            await JSONResponse(
                {"detail": "Uploads are busy. Try again shortly."}, status_code=429
            )(scope, receive, send)
            return
        remaining = limit

        async def bounded_receive():
            nonlocal remaining
            message = await receive()
            remaining -= len(message.get("body", b""))
            if remaining < 0:
                raise HTTPException(413, "Request is too large")
            return message

        if upload:
            self.uploads_in_progress += 1
        try:
            await self.app(scope, bounded_receive, send)
        finally:
            if upload:
                self.uploads_in_progress -= 1


@asynccontextmanager
async def lifespan(app):
    upgrade_schema(engine)
    yield


app = FastAPI(lifespan=lifespan)
app.add_middleware(BodyLimits)


@app.get("/health")
def health():
    # The server starts accepting requests only after the lifespan migration.
    return {"ready": True}


@app.get("/v1/source")
def source():
    return {"license": "AGPL-3.0-only", "url": env.get("SOURCE_URL", "")}


def db_session():
    with Session(engine, expire_on_commit=False) as db:
        yield db


DB = Depends(db_session)


def digest(s):
    return hashlib.sha256(s.encode()).hexdigest()


def parse_bearer(authorization):
    prefix, _, token = authorization.partition(" ")
    if prefix.lower() != "bearer" or not token or len(token) > 128:
        raise HTTPException(401, "Log in again")
    return digest(token)


def auth(authorization: str = Header(""), db: Session = DB):
    user = db.scalar(
        select(User).where(
            User.token == parse_bearer(authorization),
            User.expiry > time.time(),
        )
    )
    if not user:
        raise HTTPException(401, "Log in again")
    return user


def lock_account(db, account, token=None):
    """Serialize ownership, revocation and job transitions on the account row.

    An UPDATE takes a write lock on PostgreSQL and SQLite. The returned row
    also refreshes any cached session state before a caller makes a decision.
    """
    query = update(User).where(User.account_id == account)
    if token is not None:
        query = query.where(User.token == token, User.expiry > time.time())
    return db.scalar(
        query.values(expiry=User.expiry).returning(User),
        execution_options={"populate_existing": True},
    )


def lock_session(db, user):
    current = lock_account(db, user.account_id, user.token)
    if current is None:
        raise HTTPException(401, "Log in again")
    return current


AUTH = Depends(auth)


class Account(BaseModel):
    username: str = Field(pattern=r"^[a-z0-9_]{3,32}$")
    password: str = Field(min_length=12, max_length=128)


def issue(user, db):
    token = secrets.token_urlsafe(40)
    user.token = digest(token)
    user.expiry = time.time() + DAY * 30
    db.add(user)
    try:
        db.commit()
    except IntegrityError:
        raise HTTPException(409, "Name unavailable")
    return {"token": token, "account_id": user.account_id}


@app.post("/v1/register")
def register(body: Account, db: Session = DB):
    return issue(User(name=body.username, password=hasher.hash(body.password)), db)


@app.post("/v1/login")
def login(body: Account, db: Session = DB):
    user = db.get(User, body.username)
    try:
        if user and hasher.verify(user.password, body.password):
            # An old verification cannot renew a replacement account.
            current = lock_account(db, user.account_id)
            if current:
                return issue(current, db)
    except VerifyMismatchError:
        pass
    raise HTTPException(401, "Invalid credentials")


@app.post("/v1/logout")
def logout(user: User = AUTH, db: Session = DB):
    lock_session(db, user).expiry = 0
    db.commit()


def insert(db, user, kind, state, data, due=None, request_key=None):
    entry = Item(
        owner=user.account_id,
        kind=kind,
        state=state,
        data=data,
        due=due if due is not None else time.time(),
        request_key=request_key,
    )
    db.add(entry)
    db.commit()
    return {"id": entry.id, "state": state}


def owned(db, user, key, kind):
    entry = db.get(Item, key, populate_existing=True)
    if (
        not entry
        or entry.owner != user.account_id
        or entry.kind != kind
        or (kind == "asset" and entry.state != "ready")
    ):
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
    lock_session(db, user)
    entries = db.scalar(
        select(func.count())
        .select_from(Item)
        .filter_by(owner=user.account_id, kind="template")
    )
    if entries >= 100:
        raise HTTPException(429, "Template limit reached")
    return insert(db, user, "template", "pending", body)


def bucket():
    return boto3.client(
        "s3",
        endpoint_url=env["S3_ENDPOINT"],
        config=Config(
            signature_version="s3v4",
            s3={"addressing_style": "path"},
            connect_timeout=5,
            read_timeout=30,
            retries={"total_max_attempts": 2},
        ),
    )


def store(key, body, mime):
    if env.get("LOCAL_STORE"):
        with (Path(env["LOCAL_STORE"]) / key).open("wb") as target:
            if isinstance(body, bytes):
                target.write(body)
            else:
                shutil.copyfileobj(body, target)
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


def save_asset(db, user, data: bytes | BinaryIO, mime, *, job_key=None):
    """Reserve a cleanup record before writing and make results visible atomically."""
    if isinstance(data, bytes):
        size = len(data)
    else:
        data.seek(0, 2)
        size = data.tell()
        data.seek(0)
    if not 0 < size <= ASSET_BYTES:
        raise HTTPException(413, "Invalid media size")
    owner = user.account_id
    token = user.token if job_key is None else None
    if lock_account(db, owner, token) is None:
        raise HTTPException(401, "Log in again")
    number, used = db.execute(
        select(
            func.count(),
            func.coalesce(func.sum(func.coalesce(Item.size_bytes, ASSET_BYTES)), 0),
        ).where(Item.owner == owner, Item.kind == "asset")
    ).one()
    if number >= MAX_ASSETS or used + size > ACCOUNT_ASSET_BYTES:
        raise HTTPException(
            429, "Account storage quota reached. Retry after assets expire."
        )
    item = Item(
        id=uid(),
        owner=owner,
        kind="asset",
        state="writing",
        data={"mime": mime},
        size_bytes=size,
        due=time.time() + ASSET_WRITE_LEASE,
    )
    key = item.id
    db.add(item)
    db.commit()
    try:
        if lock_account(db, owner, token) is None:
            raise HTTPException(401, "Account is unavailable")
        item = db.get(Item, key, populate_existing=True)
        if item is None or item.state != "writing":
            raise HTTPException(409, "Media reservation expired")
        if job_key is not None:
            # Reserve the matching running state inside this transaction before
            # touching storage. Rollback leaves a durable cleanup record.
            job = db.scalar(
                update(Item)
                .where(
                    Item.id == job_key,
                    Item.owner == owner,
                    Item.kind.in_(("effect", "image_edit")),
                    Item.state == "running",
                )
                .values(state="done")
                .returning(Item),
                execution_options={"populate_existing": True},
            )
            if job is None:
                raise HTTPException(409, "Effect no longer active")
            job.data = {**job.data, "result": key}
        store(key, data, mime)
        item.state = "ready"
        item.due = time.time() + DAY
        db.commit()
    except Exception:
        db.rollback()
        db.execute(
            update(Item)
            .where(Item.id == key, Item.state == "writing")
            .values(state="deleting", due=time.time())
        )
        db.commit()
        raise
    return {"id": key}


def validate_video(stream):
    """Probe local, bounded MP4 data before creating a durable asset."""
    try:
        with tempfile.TemporaryDirectory(prefix="rollfold-probe-") as scratch:
            path = Path(scratch) / "video.mp4"
            with path.open("wb") as target:
                stream.seek(0)
                shutil.copyfileobj(stream, target)
            output = subprocess.run(
                [
                    "ffprobe",
                    "-v",
                    "error",
                    "-max_alloc",
                    "33554432",
                    "-probesize",
                    "5242880",
                    "-analyzeduration",
                    "5000000",
                    "-protocol_whitelist",
                    "file",
                    "-f",
                    "mov",
                    "-enable_drefs",
                    "0",
                    "-select_streams",
                    "v:0",
                    "-show_entries",
                    "stream=codec_name,width,height,nb_frames:format=duration",
                    "-of",
                    "json",
                    "-i",
                    str(path),
                ],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                timeout=8,
                check=True,
            )
        info = json.loads(output.stdout)
        video = info["streams"][0]
        duration = float(info["format"]["duration"])
        if (
            not video.get("codec_name")
            or not math.isfinite(duration)
            or not 0 < duration <= 3600
            or not 1 <= video["width"] <= 8192
            or not 1 <= video["height"] <= 8192
            or video["width"] * video["height"] > 33_554_432
            or video.get("nb_frames") == "0"
        ):
            raise ValueError("Unsupported video stream")
    except FileNotFoundError as error:
        raise HTTPException(
            503, "This host requires ffprobe to accept video"
        ) from error
    except (
        subprocess.SubprocessError,
        KeyError,
        IndexError,
        TypeError,
        ValueError,
    ) as error:
        raise HTTPException(422, "Unsupported or damaged MP4 video") from error
    finally:
        stream.seek(0)


@app.post("/v1/assets")
def upload(file: UploadFile, user: User = AUTH, db: Session = DB):
    source = file.file
    source.seek(0, 2)
    size = source.tell()
    source.seek(0)
    if not 0 < size <= ASSET_BYTES:
        raise HTTPException(413, "Invalid media size")
    if file.content_type == "video/mp4":
        validate_video(source)
        mime = "video/mp4"
    else:
        try:
            with Image.open(source) as img:
                if (
                    img.format not in ("JPEG", "PNG")
                    or img.width * img.height > 25_000_000
                ):
                    raise HTTPException(422, "Unsupported image")
                mime = Image.MIME[img.format]
                img.verify()
        except (
            UnidentifiedImageError,
            OSError,
            Image.DecompressionBombError,
            ValueError,
        ):
            raise HTTPException(422, "Unsupported or damaged image")
    return save_asset(db, user, source, mime)


@app.get("/v1/assets/{key}")
def read_asset(key: str, user: User = AUTH, db: Session = DB):
    item = owned(db, user, key, "asset")
    return Response(
        load(key), media_type=item.data["mime"], headers={"Cache-Control": "no-store"}
    )


def require_no_publication(db, owner):
    if db.scalar(
        select(Item.id)
        .filter_by(owner=owner, kind="schedule", state="publishing")
        .limit(1)
    ):
        raise HTTPException(
            409, "A publication is already in progress. Check its status and try again."
        )


@app.delete("/v1/account")
def remove(authorization: str = Header(""), db: Session = DB):
    token = parse_bearer(authorization)
    user = db.scalar(select(User).where(User.token == token, User.expiry > time.time()))
    if user is not None:
        user = lock_account(db, user.account_id, token)
    if user is None:
        receipt = db.scalar(
            select(AccountDeletion.account_id).where(
                AccountDeletion.token == token, AccountDeletion.expires > time.time()
            )
        )
        if receipt is None:
            raise HTTPException(401, "Log in again")
        return
    owner = user.account_id
    require_no_publication(db, owner)
    db.add(AccountDeletion(account_id=owner, token=token, expires=time.time() + DAY))
    # Keep all media IDs in the database until the worker confirms removal.
    db.execute(
        update(Item)
        .where(Item.owner == owner, Item.kind == "asset", Item.state != "purging")
        .values(state="deleting", due=time.time(), claimed_at=None)
    )
    db.execute(delete(Item).where(Item.owner == owner, Item.kind != "asset"))
    db.delete(user)
    db.commit()


@app.get("/v1/instagram")
def connected(user: User = AUTH):
    return {
        "connected": bool(user.instagram),
        "schedule_idempotency": True,
        "connection_generation": user.instagram_generation if user.instagram else None,
    }


@app.post("/v1/instagram")
def connect(user: User = AUTH, db: Session = DB):
    if not env.get("IG_CLIENT_ID"):
        raise HTTPException(503, "Instagram disabled on this server")
    user = lock_session(db, user)
    if user.instagram:
        raise HTTPException(409, "Disconnect the existing Instagram account first")
    user.instagram_generation = uid()
    db.execute(delete(Item).filter_by(owner=user.account_id, kind="oauth"))
    nonce = insert(
        db,
        user,
        "oauth",
        "ready",
        {"generation": user.instagram_generation},
        time.time() + 600,
    )["id"]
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
    pending = db.execute(
        delete(Item)
        .where(Item.id == state, Item.kind == "oauth", Item.due > time.time())
        .returning(Item.owner, Item.data)
    ).one_or_none()
    if pending is None:
        raise HTTPException(400, "Instagram connection has expired")
    owner, data = pending
    generation = data.get("generation")
    db.commit()
    if generation is None:
        raise HTTPException(400, "Instagram connection has expired")
    secret = env["IG_CLIENT_SECRET"]
    try:
        response = httpx.post(
            "https://api.instagram.com/oauth/access_token",
            data={
                "client_id": env["IG_CLIENT_ID"],
                "client_secret": secret,
                "grant_type": "authorization_code",
                "redirect_uri": env["IG_CALLBACK"],
                "code": code,
            },
            timeout=15,
        )
        response.raise_for_status()
        info = response.json()
        if "data" in info:
            info = info["data"][0]
        exchanged = httpx.get(
            "https://graph.instagram.com/access_token",
            params={
                "grant_type": "ig_exchange_token",
                "client_secret": secret,
                "access_token": info["access_token"],
            },
            timeout=15,
        )
        exchanged.raise_for_status()
        account, token = str(info["user_id"]), exchanged.json()["access_token"]
    except (httpx.HTTPError, KeyError, IndexError, TypeError, ValueError):
        raise HTTPException(400, "Instagram token exchange failed")
    if not isinstance(token, str) or not token:
        raise HTTPException(400, "Instagram token exchange failed")
    saved = db.execute(
        update(User)
        .where(
            User.account_id == owner,
            User.instagram_generation == generation,
            User.instagram.is_(None),
        )
        .values(instagram=vault.encrypt(json.dumps([account, token]).encode()).decode())
    )
    if not saved.rowcount:
        raise HTTPException(
            409, "Instagram connection has expired. Reconnect in Escape."
        )
    db.commit()
    return "Connected. Return to Escape."


@app.delete("/v1/instagram")
def disconnect(user: User = AUTH, db: Session = DB):
    user = lock_session(db, user)
    require_no_publication(db, user.account_id)
    user.instagram = None
    user.instagram_generation = uid()
    db.execute(delete(Item).filter_by(owner=user.account_id, kind="oauth"))
    db.execute(
        update(Item)
        .where(
            Item.owner == user.account_id,
            Item.kind == "schedule",
            Item.state.in_(REVOCABLE_JOBS),
        )
        .values(state="cancelled")
    )
    db.commit()


class Schedule(BaseModel):
    assets: list[str] = Field(min_length=1, max_length=20)
    when: float
    caption: str = Field(max_length=2200)
    idempotency_key: str | None = Field(default=None, pattern=r"^[a-zA-Z0-9_-]{1,80}$")
    connection_generation: str | None = Field(default=None, max_length=80)


def enforce_job_limit(db, owner, kind):
    count = db.scalar(
        select(func.count())
        .select_from(Item)
        .where(Item.owner == owner, Item.kind == kind, Item.state.in_(ACTIVE_JOBS))
    )
    if count >= 100:
        raise HTTPException(429, "Too many active jobs")


@app.post("/v1/schedules")
def schedule(req: Schedule, user: User = AUTH, db: Session = DB):
    user = lock_session(db, user)
    body = req.model_dump(exclude={"idempotency_key", "connection_generation"})
    if req.connection_generation is not None:
        body["expected_generation"] = req.connection_generation
    if not math.isfinite(req.when):
        raise HTTPException(422, "Choose a time within 30 days")
    fingerprint = digest(json.dumps(body, sort_keys=True, separators=(",", ":")))
    request_key = (
        f"caller:{req.idempotency_key}"
        if req.idempotency_key
        else f"payload:{fingerprint}"
    )
    existing = db.scalar(
        select(Item).filter_by(
            owner=user.account_id,
            kind="schedule",
            request_key=request_key,
        )
    )
    if existing is not None:
        if existing.data["fingerprint"] != fingerprint:
            raise HTTPException(
                409, "This scheduling request key belongs to another post"
            )
        return {"id": existing.id, "state": existing.state}
    if (
        req.connection_generation is not None
        and req.connection_generation != user.instagram_generation
    ):
        raise HTTPException(
            409,
            "Instagram connection changed. Review Community before starting a new schedule.",
        )
    now = time.time()
    if not now < req.when < now + DAY * 30:
        raise HTTPException(422, "Choose a time within 30 days")
    enforce_job_limit(db, user.account_id, "schedule")
    for key in req.assets:
        item = owned(db, user, key, "asset")
        if item.data["mime"] == "image/png":
            raise HTTPException(422, "Use JPEG for Instagram")
        if item.data["mime"] == "video/mp4" and item.size_bytes is None:
            raise HTTPException(
                422, "Upload this video again so the server can validate it"
            )
        item.due = max(item.due, req.when + DAY)
    if not user.instagram:
        raise HTTPException(409, "Connect Instagram first")
    body["account"] = json.loads(vault.decrypt(user.instagram.encode()))[0]
    body["generation"] = user.instagram_generation
    body["fingerprint"] = fingerprint
    return insert(db, user, "schedule", "queued", body, req.when, request_key)


@app.get("/v1/schedules")
def schedules(user: User = AUTH, db: Session = DB):
    return [
        {"id": i.id, "state": i.state, "when": i.due, "caption": i.data["caption"]}
        for i in db.scalars(
            select(Item)
            .filter_by(owner=user.account_id, kind="schedule")
            .order_by(Item.due.desc())
            .limit(100)
        )
    ]


@app.delete("/v1/schedules/{key}")
def cancel(key: str, user: User = AUTH, db: Session = DB):
    lock_session(db, user)
    job = owned(db, user, key, "schedule")
    if not db.execute(
        update(Item)
        .where(Item.id == job.id, Item.state.in_(REVOCABLE_JOBS))
        .values(state="cancelled")
    ).rowcount:
        raise HTTPException(409, "The post is already publishing or finished")
    db.commit()


class Effect(BaseModel):
    asset: str
    effect: Literal["film", "sunset", "hair"]


@app.post("/v1/effects/jobs")
def request_effect(req: Effect, user: User = AUTH, db: Session = DB):
    if env.get("ENABLE_AI") != "1":
        raise HTTPException(503, "AI worker disabled")
    lock_session(db, user)
    enforce_job_limit(db, user.account_id, "effect")
    asset = owned(db, user, req.asset, "asset")
    if not asset.data["mime"].startswith("image/"):
        raise HTTPException(422)
    asset.due = max(asset.due, time.time() + DAY)
    return insert(db, user, "effect", "queued", req.model_dump())


@app.get("/v1/effects/jobs/{key}")
def status(key: str, user: User = AUTH, db: Session = DB):
    job = owned(db, user, key, "effect")
    return {"state": job.state, "result": job.data.get("result")}


class ImageEdit(BaseModel):
    asset: str = Field(pattern=r"^[a-f0-9]{32}$")
    mask: str = Field(pattern=r"^[a-f0-9]{32}$")
    prompt: str = Field(min_length=1, max_length=500)
    idempotency_key: str = Field(pattern=r"^[A-Za-z0-9_-]{16,80}$")


def image_edit_limit(user):
    owners = {owner.strip() for owner in env.get("IMAGE_EDIT_OWNERS", "").split(",")}
    if user.account_id not in owners:
        raise HTTPException(403, "Image editing is not enabled for this account")
    try:
        limit = int(env.get("IMAGE_EDIT_DAILY_LIMIT", "0"))
    except ValueError:
        limit = 0
    if limit < 1:
        raise HTTPException(503, "Image editing is disabled on this server")
    return limit


@app.get("/v1/image-edits")
def image_edit_access(user: User = AUTH):
    return {"daily_limit": image_edit_limit(user)}


@app.post("/v1/image-edits")
def request_image_edit(req: ImageEdit, user: User = AUTH, db: Session = DB):
    user = lock_session(db, user)
    limit = image_edit_limit(user)
    body = req.model_dump(exclude={"idempotency_key"})
    body["prompt"] = req.prompt.strip()
    if not body["prompt"] or req.asset == req.mask:
        raise HTTPException(422, "Choose a photo, mask and edit instruction")
    request_key = f"caller:{req.idempotency_key}"
    query = select(Item).filter_by(owner=user.account_id, kind="image_edit")
    existing = db.scalar(query.filter_by(request_key=request_key))
    if existing is not None:
        if any(existing.data.get(field) != value for field, value in body.items()):
            raise HTTPException(409, "This approval belongs to another image edit")
        return {"id": existing.id, "state": existing.state}
    now = int(time.time())
    daily_count = db.scalar(
        select(func.count()).select_from(Item).where(
            Item.owner == user.account_id,
            Item.kind == "image_edit",
            Item.data["submitted"].as_integer() >= now - now % DAY,
        )
    )
    if daily_count >= limit or db.scalar(query.where(Item.state.in_(ACTIVE_JOBS)).limit(1)):
        raise HTTPException(429, "Wait for the current edit or the daily limit to reset")
    for key, allowed in ((req.asset, ("image/jpeg", "image/png")), (req.mask, ("image/png",))):
        media = owned(db, user, key, "asset")
        if media.data["mime"] not in allowed or (media.size_bytes or 0) > 5_000_000:
            raise HTTPException(422, "Upload a valid photo and PNG mask up to 5 MB each")
        media.due = max(media.due, now + DAY)
    return insert(db, user, "image_edit", "queued", {**body, "submitted": now}, now, request_key)


@app.get("/v1/image-edits/{key}")
def image_edit_status(key: str, user: User = AUTH, db: Session = DB):
    job = owned(db, user, key, "image_edit")
    return {"state": job.state, "result": job.data.get("result"), "error": job.data.get("error")}
