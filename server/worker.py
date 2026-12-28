import json
import time
from functools import lru_cache
from io import BytesIO

import httpx
from celery import Celery
from PIL import Image
from sqlalchemy import select, update
from sqlalchemy.orm import Session

from api import Item, User, bucket, discard, engine, env, load, save_asset, vault

celery = Celery("flowframe", broker=env.get("REDIS_URL", "redis://redis:6379/0"))
celery.conf.beat_schedule = {"check-due": {"task": "worker.dispatch", "schedule": 15.0}}


def claim(db, key):
    result = db.execute(
        update(Item)
        .where(Item.id == key, Item.state == "queued", Item.due <= time.time())
        .values(state="running", claimed_at=time.time())
    )
    db.commit()
    return result.rowcount == 1


def reconcile(db, now):
    for state, terminal in (("running", "failed"), ("publishing", "verify")):
        db.execute(
            update(Item)
            .where(Item.state == state, Item.claimed_at < now - 7200)
            .values(state=terminal)
        )
    db.commit()


@celery.task
def dispatch():
    with Session(engine) as db:
        now = time.time()
        reconcile(db, now)
        for e in db.scalars(
            select(Item)
            .filter_by(state="queued")
            .where(Item.due <= now)
            .order_by(Item.due)
            .limit(100)
        ):
            run.apply_async(
                args=[e.id], queue="ai" if e.kind == "effect" else "celery", expires=60
            )
        for e in db.scalars(
            select(Item).where(Item.kind.in_(["asset", "oauth"]), Item.due < now)
        ):
            if e.kind == "asset":
                discard(e.id)
            db.delete(e)
        db.commit()


def publish(db, user, job):
    account, token = json.loads(vault.decrypt(user.instagram.encode()))
    if account != job.data["account"]:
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
            entry = db.get(Item, media)
            if entry.owner != user.name:
                raise ValueError()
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
        db.refresh(user)
        if (
            not user.instagram
            or json.loads(vault.decrypt(user.instagram.encode()))[0] != account
        ):
            raise ValueError()
        db.refresh(job)
        if job.state != "running":
            raise RuntimeError("Claim expired")
        job.claimed_at = time.time()
        job.state = "publishing"
        job.data = {**job.data, "container": key}
        db.commit()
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
    image = Image.open(BytesIO(load(job.data["asset"]))).convert("RGB")
    image.thumbnail((1280, 1280))
    result = (
        recolor(image)
        if job.data["effect"] == "hair"
        else pipeline()(
            image=image,
            prompt=prompts[job.data["effect"]],
            negative_prompt=" ",
            true_cfg_scale=4.0,
        ).images[0]
    )
    buf = BytesIO()
    result.save(buf, "PNG")
    return save_asset(db, user, buf.getvalue(), "image/png")["id"]


@celery.task
def run(key):
    with Session(engine, expire_on_commit=False) as db:
        if not claim(db, key):
            return
        job = db.get(Item, key)
        user = db.get(User, job.owner)
        try:
            fn = effect if job.kind == "effect" else publish
            result = fn(db, user, job)
            job.state = "done"
            job.data = {**job.data, "result": result}
        except Exception:  # noqa: BLE001 - store terminal state without leaking provider details
            db.rollback()
            job = db.get(Item, key)
            if not job:
                return
            # An ambiguous response must never trigger a second publish request.
            job.state = "verify" if job.state == "publishing" else "failed"
        db.commit()
