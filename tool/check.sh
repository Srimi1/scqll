#!/bin/sh
set -eu
. ./tool/environment.sh
flutter pub get --enforce-lockfile
flutter analyze --no-pub
if command -v ffmpeg >/dev/null && command -v ffprobe >/dev/null; then
    export FLOWFRAME_FFMPEG_TEST=1
fi
flutter test --no-pub
(cd server && uv run --locked ruff check api.py worker.py tests && uv run --locked pytest -q)
