# Escape optional services

The mobile editor works without this stack. Run it on a host with Docker Compose v2, public HTTPS ingress and a private S3-compatible bucket. PostgreSQL stores users and job records. Redis carries Celery task IDs. The API binds to localhost. The worker includes a single scheduler. Keep one worker instance when using bundled Beat.

## Configure a host

1. In this folder, copy `.env.example` to `.env`. Generate independent random values for DB_PASSWORD and ADMIN_TOKEN with `openssl rand -hex 32`. Generate the Fernet ENCRYPTION_KEY with `openssl rand -base64 32 | tr '+/' '-_'`. Keep this key stable, private and backed up. Keep the database URL expansion in the example. Never commit a populated environment file.
2. Configure S3_ENDPOINT with the accessible HTTPS object-store origin, S3_BUCKET, region and scoped AWS access credentials. Use a private bucket and allow the service to read, write and delete objects. A remote service must be able to fetch short-lived signed URLs. The test-only LOCAL_STORE setting does not support Instagram publishing.
3. Set SOURCE_URL to an HTTPS copy of the exact source, license and build instructions for your deployment. The Community screen links to it through GET /v1/source.
4. Run `docker compose config --quiet` then `docker compose up --build -d`. Route the HTTPS hostname to 127.0.0.1 port 8000 using [the Nginx example](nginx.rollfold.conf.example). It sets body limits, throughput and simultaneous-connection limits, and stricter limits for login and registration. Set the hostname and certificate paths and validate the proxy with `nginx -t` before exposing it. If there is another proxy or load balancer in front, configure trusted real-IP forwarding before using IP limits. Keep query strings, credentials and media out of proxy logs. For the API schema, access /docs over the local API port.
5. Open Community, enter the origin and register. A login rotates the user's one active session. Sessions expire after 30 days. No original photos or videos are included in shared layout submissions. Text and the title are public after moderation. Use GET /v1/moderation and POST /v1/templates/{id}/approve or /reject with the administrative bearer token. Never paste that token into the mobile app.

## Instagram

Create an Instagram API application with Instagram Login for professional accounts. Set IG_CLIENT_ID, IG_CLIENT_SECRET, IG_CALLBACK (the exact registered HTTPS URL ending in /v1/instagram/callback) and IG_VERSION (a supported version including its v prefix). Obtain the necessary Meta permissions for the intended accounts. Connect from Community, authorize in the browser and refresh. Select JPG or video exports, then Schedule and confirm the posting time. The app converts device-local time to Unix time.

Jobs accept 1–20 items and dates within 30 days. Files are capped at 100 MB each, 150 stored files and 1 GB of reserved or stored assets per account. The API verifies images and probes MP4 before accepting them. Old assets with unknown sizes count as 100 MB until they expire. Re-upload legacy videos before scheduling them again. The scheduler retains assets while jobs need them, including delayed and running jobs. Other assets expire after 24 hours or 24 hours after their last scheduled use, whichever comes later.

API clients may pass a stable `idempotency_key` on a scheduling retry with the same asset IDs, timestamp and caption. A separate post uses a new key. The dispatcher leases queued work and recovers unclaimed leases without double-running it.

Inspect status from Community. Disconnect cancels queued jobs and work that has not begun publishing. If publishing has already started, the API returns a conflict. Check its final state and retry disconnect. If a publish outcome is uncertain, the worker records **verify**. Check Instagram before creating a replacement. The worker never automatically repeats an ambiguous publish.

Account deletion disables access and removes the account, templates and work records in one transaction. Keep the worker and scheduler running so they can delete the reserved private media asynchronously and retry storage errors. A repeat deletion with the same bearer confirms the original deletion for up to 24 hours. A deletion can conflict while publishing is in progress.

## Optional AI worker

Use a Linux host with compatible NVIDIA runtime and enough VRAM for Qwen-Image-Edit. Set ENABLE_AI=1 and HF_CACHE to an absolute directory readable by UID 10001. Populate its hub subdirectory using the Hugging Face client with HF_HOME set to that directory. Download Qwen/Qwen-Image-Edit before starting. For auburn recoloring place Google's hair_segmenter.tflite in the root of the same directory.

```sh
HF_HOME="$HF_CACHE" hf download Qwen/Qwen-Image-Edit
curl -fL https://storage.googleapis.com/mediapipe-models/image_segmenter/hair_segmenter/float32/1/hair_segmenter.tflite -o "$HF_CACHE/hair_segmenter.tflite"
echo "2628cf3ce5f695f604cbea2841e00befcaa3624bf80caf3664bef2656d59bf84  $HF_CACHE/hair_segmenter.tflite" | shasum -a 256 -c -
docker compose --profile ai up --build -d
```

Film and sunset run the generative pipeline. Hair runs MediaPipe segmentation and tinting on the server. Cutout runs locally in the mobile app. The worker uses a read-only model directory. Review model terms independently. No paid inference API is configured.

## Development checks

Run `uv sync --locked --python 3.12` then `uv run --locked pytest -q`. Tests use isolated SQLite files and a temporary local object store. They do not publish anything. Before deployment test PostgreSQL, Redis, S3 cleanup, authorization expiry, rejected media, account deletion, approval flows and GPU jobs with controlled accounts. Video validation tests require `ffmpeg` and `ffprobe` on PATH. The container installs both. The tests include the SQLite upgrade from the v0.1.0 schema, stale OAuth state, account deletion retries, and scheduled-post authorization.

## Upgrade from v0.1.0

1. Back up the database and keep the existing encryption key. Stop the API and both workers before starting the upgrade. Check Instagram for any v0.1.0 publishing jobs in progress.
2. Build and start the new containers. On startup the API adds immutable account IDs and updates existing ownership references in one database transaction. Compose starts workers once the /health endpoint passes. If running the components separately, use the same readiness gate.
3. Users keep their logins and current session tokens. Incomplete OAuth connections must start again. Queued work is carried forward. Jobs that were running are marked failed, and publishing jobs are marked **verify** to avoid duplicate posts.
4. If a rollback is needed, stop the new stack before restoring the v0.1.0 database backup and stack. The old worker expects username-based ownership.

## OpenAI image edits

Use the standard CPU worker. Create a dedicated OpenAI project and provide its
project credential as `OPENAI_API_KEY` in the ignored `server/.env.image-worker`
file. Compose passes this file only to the standard worker. It should be
readable only by the account running Compose.

Register a private Escape account for each device through Community. Each account
supports one active session. Put the owner account UUIDs in the comma-separated
`IMAGE_EDIT_OWNERS` value in `.env` and set `IMAGE_EDIT_DAILY_LIMIT` to a positive
per-account count. The counter resets at midnight UTC and counts approvals, with
one active job allowed per account. The default limit of zero keeps jobs disabled.
Apply the service configuration through the existing Compose setup.

On a Compose deployment, look up the owner UUIDs locally by username.

```sh
docker compose exec db psql -U studio -d studio -c 'SELECT name, account_id FROM users ORDER BY name;'
```

The private API accepts an owned source image, grayscale PNG edit mask,
instruction and stable approval key. The worker stores inputs and results in
the existing private media store. Media expires through the existing daily
cleanup, with inputs retained while a job needs them. Image requests use a
separately billed OpenAI API project. A repeated approval key recovers its
existing job. The worker makes one provider request per job and leaves ambiguous
results for review.
