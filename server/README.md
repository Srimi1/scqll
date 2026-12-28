# FlowFrame optional services

The mobile editor works without this stack. Run it on a host with Docker Compose v2, public HTTPS ingress and a private S3-compatible bucket. PostgreSQL stores users and job records. Redis carries Celery task IDs. The API binds to localhost. The worker includes a single scheduler. Keep one worker instance when using bundled Beat.

## Configure a host

1. In this folder, copy `.env.example` to `.env`. Generate independent random values for DB_PASSWORD and ADMIN_TOKEN with `openssl rand -hex 32`. Generate the Fernet ENCRYPTION_KEY with `openssl rand -base64 32 | tr '+/' '-_'`. Keep this key stable, private and backed up. Keep the database URL expansion in the example. Never commit a populated environment file.
2. Configure S3_ENDPOINT with the accessible HTTPS object-store origin, S3_BUCKET, region and scoped AWS access credentials. Use a private bucket and allow the service to read, write and delete objects. A remote service must be able to fetch short-lived signed URLs. The test-only LOCAL_STORE setting does not support Instagram publishing.
3. Set SOURCE_URL to an HTTPS copy of the exact source, license and build instructions for your deployment. The Community screen links to it through GET /v1/source.
4. Run `docker compose config --quiet` then `docker compose up --build -d`. Route the selected HTTPS hostname to 127.0.0.1 port 8000. Configure ingress request limits, sign-in throttling, storage quotas and TLS before public use. Disable logging of query strings, tokens, OAuth codes and media. Keep untrusted users off an unprotected instance. Inspect /docs for the API schema.
5. Open Community, enter the origin and register. A login rotates the user's one active session. Sessions expire after 30 days. No original photos or videos are included in shared layout submissions. Text and the title are public after moderation. Use GET /v1/moderation and POST /v1/templates/{id}/approve or /reject with the administrative bearer token. Never paste that token into the mobile app.

## Instagram

Create an Instagram API application with Instagram Login for professional accounts. Set IG_CLIENT_ID, IG_CLIENT_SECRET, IG_CALLBACK (the exact registered HTTPS URL ending in /v1/instagram/callback) and IG_VERSION (a supported version including its v prefix). Obtain the necessary Meta permissions for the intended accounts. Connect from Community, authorize in the browser and refresh. Select JPG or video exports, then Schedule and confirm the posting time. The app converts device-local time to Unix time.

Jobs accept 1–20 items and dates within 30 days. Files are capped at 100 MB each. Assets expire after 24 hours or 24 hours after the last scheduled use, whichever comes later. Keep the scheduler running for cleanup. Inspect status from Community. Reconnect expired Instagram accounts. If a publish outcome is uncertain, the worker records **verify**. Check Instagram before creating a replacement. The worker never automatically repeats an ambiguous publish. Cancelling a queued job does not retract a post already submitted.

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

Run `uv sync --locked --python 3.12` then `uv run --locked pytest -q`. Tests use isolated SQLite files and a temporary local object store. They do not publish anything. Before deployment test PostgreSQL, Redis, S3 cleanup, authorization expiry, rejected media, account deletion, approval flows and GPU jobs with controlled accounts. There is no production database migration history yet. Start with a fresh database.
