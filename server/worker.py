import base64
import json
import logging
import time
from functools import lru_cache
from io import BytesIO

import httpx
from botocore.exceptions import BotoCoreError, ClientError
from celery import Celery
from kombu.exceptions import OperationalError
from PIL import Image, ImageChops, ImageOps
from sqlalchemy import and_, delete, or_, select, update
from sqlalchemy.orm import Session

from api import (
    ACTIVE_JOBS,
    AccountDeletion,
    Item,
    User,
    bucket,
    discard,
    engine,
    env,
    image_edit_limit,
    load,
    lock_account,
    owned,
    save_asset,
    validate_video,
    vault,
)

celery = Celery("flowframe", broker=env.get("REDIS_URL", "redis://redis:6379/0"))
celery.conf.beat_schedule = {"check-due": {"task": "worker.dispatch", "schedule": 15.0}}


logger = logging.getLogger(__name__)
DISPATCH_LEASE = 120
CLEANUP_LEASE = 180
CLEANUP_RETRY = 60
JOB_TIMEOUT = 7200
BATCH_SIZE = 100


def claim(db, key):
    now = time.time()
    result = db.execute(
        update(Item)
        .where(
            Item.id == key,
            Item.kind.in_(("schedule", "effect", "image_edit")),
            Item.state.in_(("queued", "dispatched")),
            Item.due <= now,
        )
        .values(state="running", claimed_at=now)
    )
    db.commit()
    return result.rowcount == 1


def reconcile(db, now):
    db.execute(
        update(Item)
        .where(Item.kind == "image_edit", Item.state == "running", Item.claimed_at < now - JOB_TIMEOUT)
        .values(state="unknown", claimed_at=None)
    )
    for state, terminal, timeout in (
        ("dispatched", "queued", DISPATCH_LEASE),
        ("running", "failed", JOB_TIMEOUT),
        ("publishing", "verify", JOB_TIMEOUT),
    ):
        db.execute(
            update(Item)
            .where(Item.state == state, Item.claimed_at < now - timeout)
            .values(state=terminal, claimed_at=None)
        )
    db.commit()


def reserve_dispatch(db, kind, now):
    ids = db.scalars(
        select(Item.id)
        .where(Item.kind == kind, Item.state == "queued", Item.due <= now)
        .order_by(Item.due, Item.id)
        .limit(BATCH_SIZE)
    ).all()
    if not ids:
        return []
    leased = db.scalars(
        update(Item)
        .where(Item.id.in_(ids), Item.state == "queued")
        .values(state="dispatched", claimed_at=now)
        .returning(Item.id)
    ).all()
    db.commit()
    return leased


def asset_needed(db, asset):
    for job in db.scalars(
        select(Item).where(
            Item.owner == asset.owner,
            Item.kind.in_(("schedule", "effect", "image_edit")),
            Item.state.in_(ACTIVE_JOBS),
        )
    ):
        if asset.id in (job.data.get("asset"), job.data.get("mask")) or asset.id in job.data.get("assets", []):
            return True
    return False


def cleanup_media(db, now):
    expired = or_(
        and_(Item.state.in_(("ready", "writing", "deleting")), Item.due <= now),
        and_(Item.state == "purging", Item.claimed_at < now - CLEANUP_LEASE),
    )
    candidates = db.execute(
        select(Item.id, Item.owner)
        .where(Item.kind == "asset", expired)
        .order_by(Item.due, Item.id)
        .limit(BATCH_SIZE)
    ).all()
    for key, owner in candidates:
        lock_account(db, owner)
        asset = db.scalar(select(Item).where(Item.id == key, expired))
        if asset is None:
            db.rollback()
            continue
        if asset.state == "ready" and asset_needed(db, asset):
            # Bound repeated scans of the same rows while their jobs run.
            asset.due = max(asset.due, now + 300)
            db.commit()
            continue
        lease = time.time()
        acquired = db.execute(
            update(Item)
            .where(Item.id == key, expired)
            .values(state="purging", claimed_at=lease)
        ).rowcount
        db.commit()
        if not acquired:
            continue
        matching = (Item.id == key, Item.state == "purging", Item.claimed_at == lease)
        try:
            discard(key)
        except (OSError, BotoCoreError, ClientError):
            # Leave a retryable record, including after an ambiguous delete.
            logger.warning("Object cleanup needs retry for asset %s", key)
            db.execute(
                update(Item)
                .where(*matching)
                .values(
                    state="deleting", due=time.time() + CLEANUP_RETRY, claimed_at=None
                )
            )
        else:
            db.execute(delete(Item).where(*matching))
        db.commit()
    db.execute(delete(Item).where(Item.kind == "oauth", Item.due < now))
    db.execute(delete(AccountDeletion).where(AccountDeletion.expires < now))
    db.commit()


@celery.task
def dispatch():
    with Session(engine) as db:
        now = time.time()
        reconcile(db, now)
        for kind, queue in (("schedule", "celery"), ("effect", "ai"), ("image_edit", "celery")):
            for key in reserve_dispatch(db, kind, now):
                try:
                    run.apply_async(args=[key], queue=queue, expires=DISPATCH_LEASE)
                except (OperationalError, OSError):
                    # Lease expiry permits re-dispatch after broker recovery.
                    logger.warning("Could not queue %s job %s", kind, key)
                    break
        cleanup_media(db, now)


def authorize_publish(db, owner, job_id, generation, container):
    user = lock_account(db, owner)
    if not user or not user.instagram or user.instagram_generation != generation:
        db.rollback()
        return False
    job = db.get(Item, job_id, populate_existing=True)
    if (
        job is None
        or job.owner != owner
        or job.kind != "schedule"
        or job.state != "running"
        or job.data.get("generation") != generation
    ):
        db.rollback()
        return False
    result = db.execute(
        update(Item)
        .where(Item.id == job_id, Item.state == "running")
        .values(
            state="publishing",
            claimed_at=time.time(),
            data={**job.data, "container": container},
        )
    )
    db.commit()
    return bool(result.rowcount)


def publish(db, user, job):
    account, token = json.loads(vault.decrypt(user.instagram.encode()))
    generation = job.data.get("generation")
    if account != job.data.get("account") or user.instagram_generation != generation:
        raise ValueError("Reconnect account")
    base = "https://graph.instagram.com/" + env["IG_VERSION"] + "/"
    with httpx.Client(
        base_url=base, headers={"Authorization": "Bearer " + token}, timeout=30
    ) as client:

        def post(path, fields):
            return (
                client.post(f"{account}/{path}", data=fields)
                .raise_for_status()
                .json()["id"]
            )

        def ready(key):
            for _ in range(60):
                status = (
                    client.get(key, params={"fields": "status_code"})
                    .raise_for_status()
                    .json()["status_code"]
                )
                if status == "FINISHED":
                    return
                if status != "IN_PROGRESS":
                    raise RuntimeError("Rejected")
                time.sleep(5)
            raise TimeoutError()

        assets = job.data["assets"]
        children = []
        for media in assets:
            entry = owned(db, user, media, "asset")
            url = bucket().generate_presigned_url(
                "get_object",
                Params={"Bucket": env["S3_BUCKET"], "Key": media},
                ExpiresIn=3600,
            )
            fields = (
                {"is_carousel_item": "true"}
                if len(assets) > 1
                else {"caption": job.data["caption"]}
            )
            if entry.data["mime"] == "video/mp4":
                if entry.size_bytes is None:
                    # A legacy queued job may refer to a video uploaded before
                    # the service added validation.
                    validate_video(BytesIO(load(media)))
                fields.update(
                    video_url=url, media_type="VIDEO" if len(assets) > 1 else "REELS"
                )
            else:
                fields["image_url"] = url
            child = post("media", fields)
            ready(child)
            children.append(child)
        key = children[0]
        if len(children) > 1:
            key = post(
                "media",
                {
                    "media_type": "CAROUSEL",
                    "children": ",".join(children),
                    "caption": job.data["caption"],
                },
            )
            ready(key)
        if not authorize_publish(db, user.account_id, job.id, generation, key):
            raise RuntimeError("Publication was revoked")
        # Keep the account and durable publication row locked through the
        # bounded external call. A paused worker cannot publish after a stale
        # lease is reconciled and disconnect has acknowledged revocation.
        current = lock_account(db, user.account_id)
        if current is None or current.instagram_generation != generation:
            raise RuntimeError("Publication was revoked")
        locked = db.execute(
            update(Item)
            .where(Item.id == job.id, Item.state == "publishing")
            .values(state="publishing")
        ).rowcount
        if not locked:
            raise RuntimeError("Publication lease expired")
        return post("media_publish", {"creation_id": key})


@lru_cache(maxsize=1)
def pipeline():
    import torch
    from diffusers import QwenImageEditPipeline

    pipe = QwenImageEditPipeline.from_pretrained(
        "Qwen/Qwen-Image-Edit", torch_dtype=torch.bfloat16, local_files_only=True
    )
    return pipe.to("cuda")


def recolor(image):
    import mediapipe as mp
    import numpy as np
    from mediapipe.tasks.python import vision
    from PIL import ImageOps

    options = vision.ImageSegmenterOptions(
        base_options=mp.tasks.BaseOptions(
            model_asset_path="/models/hair_segmenter.tflite"
        ),
        output_confidence_masks=True,
    )
    with vision.ImageSegmenter.create_from_options(options) as segmenter:
        source = mp.Image(image_format=mp.ImageFormat.SRGB, data=np.asarray(image))
        result = segmenter.segment(source)
        mask = result.confidence_masks[-1].numpy_view().squeeze()
        matte = Image.fromarray(np.clip(mask * 210, 0, 255).astype(np.uint8)).resize(
            image.size
        )
    tint = ImageOps.colorize(image.convert("L"), black="#30100e", white="#f8b076")
    return Image.composite(tint, image, matte)


def effect(db, user, job):
    prompts = {
        "film": "Apply warm instant film grain and a faded print look.",
        "sunset": "Relight with soft golden-hour sunlight.",
    }
    entry = owned(db, user, job.data["asset"], "asset")
    key, effect_name, owner = job.id, job.data["effect"], user.account_id
    image = Image.open(BytesIO(load(entry.id))).convert("RGB")
    db.rollback()  # Release the read transaction while inference runs.
    image.thumbnail((1280, 1280))
    result = (
        recolor(image)
        if effect_name == "hair"
        else pipeline()(
            image=image,
            prompt=prompts[effect_name],
            negative_prompt=" ",
            true_cfg_scale=4.0,
        ).images[0]
    )
    buf = BytesIO()
    result.save(buf, "PNG")
    current = db.scalar(select(User).where(User.account_id == owner))
    if current is None:
        return None
    return save_asset(db, current, buf.getvalue(), "image/png", job_key=key)["id"]


def png_bytes(image):
    buffer = BytesIO()
    image.save(buffer, "PNG")
    return buffer.getvalue()


class ImageEditOutcomeUnknown(RuntimeError):
    pass


def edit_photo(photo, mask, prompt, api_key):
    original = Image.open(BytesIO(photo))
    mode = "RGBA" if "A" in original.getbands() or "transparency" in original.info else "RGB"
    source = original.convert(mode)
    editable = Image.open(BytesIO(mask)).convert("L")
    if source.size != editable.size or max(source.size) > 2160 or not editable.getbbox():
        raise ValueError("Invalid image edit dimensions or empty selection")

    width, height = source.size
    size = (1536, 1024) if width > height * 1.2 else (1024, 1024)
    if height > width * 1.2:
        size = (1024, 1536)
    scaled = ImageOps.contain(source.convert("RGB"), size)
    left = (size[0] - scaled.width) // 2
    top = (size[1] - scaled.height) // 2
    frame = (left, top, left + scaled.width, top + scaled.height)
    input_image = Image.new("RGB", size)
    input_image.paste(scaled, (left, top))
    alpha = Image.new("L", size, 255)
    alpha.paste(ImageChops.invert(editable.resize(scaled.size)), (left, top))
    provider_mask = Image.new("RGBA", size)
    provider_mask.putalpha(alpha)

    def inline(image):
        return "data:image/png;base64," + base64.b64encode(png_bytes(image)).decode()

    response = httpx.post(
        "https://api.openai.com/v1/images/edits",
        headers={"Authorization": f"Bearer {api_key}"},
        json={
            "model": "gpt-image-2.6-flare",
            "images": [{"image_url": inline(input_image)}],
            "mask": {"image_url": inline(provider_mask)},
            "prompt": prompt,
            "size": f"{size[0]}x{size[1]}",
            "quality": "medium",
            "output_format": "png",
            "store": False,
            "n": 1,
        },
        timeout=httpx.Timeout(180, connect=10),
    )
    response.raise_for_status()
    try:
        encoded = response.json()["data"][0]["b64_json"]
        if len(encoded) > 28_000_000:
            raise ValueError("Image edit result is too large")
        with Image.open(BytesIO(base64.b64decode(encoded, validate=True))) as result:
            if result.size != size:
                raise ValueError("Unexpected image edit dimensions")
            edited = result.convert(mode).crop(frame).resize(source.size, Image.Resampling.LANCZOS)
        return png_bytes(Image.composite(edited, source, editable))
    except (KeyError, IndexError, TypeError, ValueError, OSError) as error:
        raise ImageEditOutcomeUnknown("Provider output could not be decoded") from error


def image_edit(db, user, job):
    api_key = env.get("OPENAI_API_KEY")
    if not api_key:
        raise ValueError("Image edit worker is not configured")
    image_edit_limit(user)
    photo = owned(db, user, job.data["asset"], "asset")
    mask = owned(db, user, job.data["mask"], "asset")
    key, owner, prompt = job.id, user.account_id, job.data["prompt"]
    asset_keys = (photo.id, mask.id)
    db.rollback()
    result = edit_photo(*(load(item) for item in asset_keys), prompt, api_key)
    try:
        current = db.scalar(select(User).where(User.account_id == owner))
        if current is not None:
            save_asset(db, current, result, "image/png", job_key=key)
    except Exception as error:
        raise ImageEditOutcomeUnknown("Provider output could not be saved") from error


@celery.task
def run(key):
    with Session(engine, expire_on_commit=False) as db:
        if not claim(db, key):
            return
        kind = None
        try:
            job = db.get(Item, key)
            if job is None or job.state != "running":
                return
            kind = job.kind
            user = db.scalar(select(User).where(User.account_id == job.owner))
            if user is None:
                raise RuntimeError("Account no longer exists")
            if job.kind == "effect":
                effect(db, user, job)
                return
            if job.kind == "image_edit":
                image_edit(db, user, job)
                return
            result = publish(db, user, job)
            current = db.get(Item, key, populate_existing=True)
            if current is not None:
                db.execute(
                    update(Item)
                    .where(Item.id == key, Item.state.in_(("publishing", "verify")))
                    .values(state="done", data={**current.data, "result": result})
                )
        except Exception as error:  # noqa: BLE001 - user jobs terminate on provider failure
            db.rollback()
            if kind == "image_edit":
                job = db.get(Item, key, populate_existing=True)
                if job is not None and job.state == "running":
                    if isinstance(error, (httpx.TransportError, ImageEditOutcomeUnknown)) or (
                        isinstance(error, httpx.HTTPStatusError) and error.response.status_code >= 500
                    ):
                        job.data = {**job.data, "error": "outcome_unknown"}
                    job.state = "failed"
                db.commit()
                return
            # Do not overwrite a cancelled, completed or deleted job. Never
            # retry an ambiguous call to the external publication endpoint.
            for state, terminal in (("running", "failed"), ("publishing", "verify")):
                db.execute(
                    update(Item).filter_by(id=key, state=state).values(state=terminal)
                )
        db.commit()
